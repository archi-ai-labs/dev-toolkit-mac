import { spawn } from 'node:child_process';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

/**
 * Asking a command line tool that somebody may or may not have, once, with a time limit.
 *
 * Unlike `run()` in `sh.js` a caller sees what the tool wrote as an error, because that is where these tools say
 * "sign in first". That text can name an account, so it is only ever matched against a few words: never kept, logged
 * or sent on.
 */

/** launchd gives a short PATH and reads no shell profile, so the usual places for such tools are looked through too. */
export const TOOL_DIRS = [
  ...(process.env.PATH ?? '').split(':'),
  '/opt/homebrew/bin',
  '/usr/local/bin',
  path.join(os.homedir(), '.local/bin'),
  path.join(os.homedir(), '.npm-global/bin'),
  path.join(os.homedir(), '.bun/bin'),
  path.dirname(process.execPath), // tools installed with npm stand beside the Node that runs this
].filter((d, i, all) => path.isAbsolute(d) && all.indexOf(d) === i);

/** Full path of a tool, or null when this Mac does not have it. */
export async function findTool(name, dirs = TOOL_DIRS) {
  for (const dir of dirs) {
    const file = path.join(dir, name);
    try {
      if ((await fs.stat(file)).isFile()) {
        await fs.access(file, fs.constants.X_OK);
        return file;
      }
    } catch {
      /* not here */
    }
  }
  return null;
}

const MAX_OUT = 1024 * 1024;
const MAX_ERR = 16 * 1024;

/**
 * Runs `cmd` until it exits, `timeoutMs` passes or `onLine` says it has enough. Never throws.
 *
 * `onLine(line, send)` turns the call into a conversation: it gets each line the tool prints and may `send` a line
 * back; a value other than undefined ends the call with that value as `answer`. Without it, stdin is closed, so a
 * tool that wants to ask something cannot wait for a person.
 */
export function askTool(cmd, args, { timeoutMs = 15_000, onLine = null, first = null } = {}) {
  return new Promise((resolve) => {
    let out = '';
    let err = '';
    let rest = '';
    let done = false;
    const child = spawn(cmd, args, {
      cwd: os.tmpdir(), // these tools take the folder they start in for a project
      env: { ...process.env, PATH: TOOL_DIRS.join(':') },
      stdio: [onLine ? 'pipe' : 'ignore', 'pipe', 'pipe'],
    });
    const end = (more) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      child.kill('SIGKILL');
      resolve({ out, err, timedOut: false, answer: undefined, ...more });
    };
    const timer = setTimeout(() => end({ timedOut: true }), timeoutMs);
    const send = (line) => {
      if (!done) child.stdin.write(`${line}\n`);
    };
    child.on('error', () => end({ failed: true }));
    child.on('close', () => end({}));
    child.stderr.setEncoding('utf8').on('data', (d) => {
      if (err.length < MAX_ERR) err += d;
    });
    child.stdout.setEncoding('utf8').on('data', (d) => {
      if (!onLine) {
        out += d;
        if (out.length > MAX_OUT) end({ failed: true });
        return;
      }
      rest += d;
      if (rest.length > MAX_OUT) return end({ failed: true });
      for (let i = rest.indexOf('\n'); i >= 0 && !done; i = rest.indexOf('\n')) {
        const line = rest.slice(0, i);
        rest = rest.slice(i + 1);
        const answer = onLine(line, send);
        if (answer !== undefined) end({ answer });
      }
    });
    if (onLine) {
      child.stdin.on('error', () => {}); // the tool left first: `close` tells the rest
      for (const line of first ?? []) send(line);
    }
  });
}

/** Why a tool gave no answer, from its own words. */
export function whyNot({ err = '', timedOut = false } = {}) {
  if (timedOut) return 'timeout';
  if (/sign(ed)?[ -]?in|log(ged)?[ -]?in|not authenticated|unauthenticated|unauthorized|\b401\b/i.test(err)) return 'signed-out';
  if (/dial tcp|no such host|network|unreachable|connection (refused|reset)|could not resolve|i\/o timeout|offline|error sending request/i.test(err)) return 'offline';
  if (/unknown (sub)?command|unrecognized|unexpected argument|flag provided but not defined/i.test(err)) return 'old-tool';
  return 'failed';
}
