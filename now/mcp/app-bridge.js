/**
 * The line from NOW to the running Dev Buddy app, which stays the only writer of its own data
 * (devtools/macos/Agent). One request per connection over a Unix socket in the app's support folder.
 *
 * Who may use it: a program on this Mac that sends the key from that folder. A request that came through a
 * tunnel is refused whatever it sends (`server.js` refuses it for all of /mcp): the Host rule alone does not stop it, because `cloudflared` is told to
 * rewrite the Host header to localhost (devtools/macos/Tools/Tunnel.swift).
 */
import crypto from 'node:crypto';
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';

export const MOST_ANSWER = 1024 * 1024;

export const supportDir = () => path.join(os.homedir(), 'Library', 'Application Support', 'Dev Tools');

/** Headers only a proxy or a tunnel adds. A program calling this Mac directly sends none of them. */
export function cameThroughProxy(headers) {
  return Object.keys(headers).some((name) => /^(cf-|x-forwarded-|cdn-loop$|forwarded$|via$|x-real-ip$)/i.test(name));
}

/** "ok", "proxy" or "nokey". */
export function access(req, dir = supportDir()) {
  if (cameThroughProxy(req.headers)) return 'proxy';
  let key;
  try {
    key = fs.readFileSync(path.join(dir, 'agent.key'), 'utf8').trim();
  } catch {
    return 'nokey';
  }
  const sent = /^Bearer\s+(\S+)$/i.exec(req.headers.authorization || '')?.[1] ?? '';
  const a = Buffer.from(sent);
  const b = Buffer.from(key);
  return key.length >= 64 && a.length === b.length && crypto.timingSafeEqual(a, b) ? 'ok' : 'nokey';
}

/** The name the client gives itself. Recorded as such by the app, never trusted. */
export const clientName = (headers) => String(headers['x-agent-name'] || headers['user-agent'] || '').split(' ')[0].slice(0, 40);

const NOT_RUNNING = 'Dev Buddy is not running, or is older than this server. Ask the user to open Dev Buddy. Nothing was changed.';

/** Resolves to the app's `{ ok, result }` or `{ ok: false, error, current? }`; never rejects. */
export function callApp(action, args, { client = '', dir = supportDir(), timeoutMs = 30_000 } = {}) {
  return new Promise((resolve) => {
    let done = false;
    const chunks = [];
    let size = 0;
    const finish = (value) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      socket.destroy();
      resolve(value);
    };
    const fail = (error) => finish({ ok: false, error });
    const socket = net.createConnection(path.join(dir, 'agent.sock'));
    const timer = setTimeout(() => fail('Dev Buddy did not answer in time. Read again before repeating a change.'), timeoutMs);
    socket.on('error', () => fail(NOT_RUNNING));
    socket.on('connect', () => socket.write(`${JSON.stringify({ action, args, client })}\n`));
    socket.on('data', (chunk) => {
      chunks.push(chunk);
      size += chunk.length;
      if (size > MOST_ANSWER) fail('The answer is too large.');
    });
    socket.on('end', () => {
      try {
        finish(JSON.parse(Buffer.concat(chunks).toString('utf8')));
      } catch {
        fail(chunks.length ? 'Dev Buddy sent an answer that could not be read.' : NOT_RUNNING);
      }
    });
  });
}
