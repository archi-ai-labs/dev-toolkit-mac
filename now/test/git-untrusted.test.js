import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { collectGit } from '../src/collect/git.js';
import { git } from '../src/lib/sh.js';

// A folder unpacked from an archive can carry its own .git, whose settings name programs git runs. NOW only reads,
// so scanning such a folder must run none of them. Each case uses a real repository and a program that leaves a mark.

const sh = (cwd, ...args) =>
  new Promise((resolve, reject) =>
    execFile('git', ['-c', 'user.email=t@t', '-c', 'user.name=T', '-c', 'commit.gpgSign=false', ...args], { cwd }, (err, out) =>
      err ? reject(err) : resolve(String(out).trim()),
    ),
  );
const exists = (p) => fs.access(p).then(() => true, () => false);

async function repo(t) {
  const base = await fs.realpath(await fs.mkdtemp(path.join(os.tmpdir(), 'now-untrusted-')));
  t.after(() => fs.rm(base, { recursive: true, force: true }));
  const dir = path.join(base, 'repo');
  await make(dir);
  const mark = path.join(base, 'ran');
  const program = path.join(base, 'program.sh');
  await fs.writeFile(program, `#!/bin/sh\necho ran >> '${mark}'\ncat\n`, { mode: 0o755 });
  return { base, dir, mark, program };
}
async function make(dir) {
  await fs.mkdir(dir, { recursive: true });
  await sh(dir, '-c', 'init.defaultBranch=main', 'init');
  await fs.writeFile(path.join(dir, 'a.txt'), 'one\n');
  await sh(dir, 'add', '.');
  await sh(dir, 'commit', '-m', 'first');
}
/** Same content, new time: git has to read the file again, which is when a filter runs. */
const touch = (file) => fs.utimes(file, new Date(), new Date(Date.now() + 5000));
async function withFilter(dir, name, program, key = 'clean') {
  await fs.mkdir(path.join(dir, '.git', 'info'), { recursive: true });
  await fs.writeFile(path.join(dir, '.git', 'info', 'attributes'), `*.txt filter=${name}\n`);
  await sh(dir, 'config', `filter.${name}.${key}`, program);
  await touch(path.join(dir, 'a.txt'));
}

async function scanRunsNothing(r) {
  const g = await collectGit(r.dir);
  assert.equal(await exists(r.mark), false, 'the scan ran a program named by the folder');
  return g;
}

test('core.fsmonitor of a scanned folder is not run', async (t) => {
  const r = await repo(t);
  await sh(r.dir, 'config', 'core.fsmonitor', r.program);
  assert.equal((await scanRunsNothing(r)).dirty, 0);
});

test('hooks of a scanned folder are not run, in .git/hooks or core.hooksPath', async (t) => {
  const r = await repo(t);
  const hooks = path.join(r.dir, '.git', 'hooks');
  await fs.mkdir(hooks, { recursive: true });
  await fs.copyFile(r.program, path.join(hooks, 'post-index-change'));
  await touch(path.join(r.dir, 'a.txt'));
  await scanRunsNothing(r);
  await sh(r.dir, 'config', 'core.hooksPath', hooks);
  await touch(path.join(r.dir, 'a.txt'));
  await scanRunsNothing(r);
});

test('a signature checker of a scanned folder is not run', async (t) => {
  const r = await repo(t);
  const tree = await sh(r.dir, 'rev-parse', 'HEAD^{tree}');
  const raw = `tree ${tree}\nauthor T <t@t> 1700000000 +0000\ncommitter T <t@t> 1700000000 +0000\ngpgsig -----BEGIN PGP SIGNATURE-----\n \n x\n -----END PGP SIGNATURE-----\n\nsigned\n`;
  const file = path.join(r.base, 'commit');
  await fs.writeFile(file, raw);
  await sh(r.dir, 'reset', '--soft', await sh(r.dir, 'hash-object', '-t', 'commit', '-w', file));
  await sh(r.dir, 'config', 'log.showSignature', 'true');
  await sh(r.dir, 'config', 'gpg.program', r.program);
  assert.equal((await scanRunsNothing(r)).lastCommit.subject, 'signed');
});

for (const key of ['clean', 'process']) {
  test(`filter.*.${key} of a scanned folder is not run`, async (t) => {
    const r = await repo(t);
    await withFilter(r.dir, 'x', r.program, key);
    assert.equal((await scanRunsNothing(r)).dirty, 0);
  });
}

test('a filter with an odd name, from an included file, is not run', async (t) => {
  const r = await repo(t);
  await withFilter(r.dir, 'a=b.C', r.program);
  const config = path.join(r.dir, '.git', 'config');
  await fs.rename(config, path.join(r.dir, '.git', 'more'));
  await fs.writeFile(config, '[core]\n\trepositoryformatversion = 0\n[include]\n\tpath = more\n');
  await scanRunsNothing(r);
});

test('a missing object is not fetched through a program', async (t) => {
  const r = await repo(t);
  await sh(r.dir, 'config', 'core.repositoryformatversion', '1');
  await sh(r.dir, 'config', 'extensions.partialClone', 'origin');
  await sh(r.dir, 'config', 'remote.origin.url', `ext::${r.program}`);
  await sh(r.dir, 'config', 'remote.origin.promisor', 'true');
  await sh(r.dir, 'config', 'protocol.ext.allow', 'always');
  const tree = await sh(r.dir, 'rev-parse', 'HEAD^{tree}');
  await fs.rm(path.join(r.dir, '.git', 'objects', tree.slice(0, 2), tree.slice(2)), { force: true });
  await scanRunsNothing(r);
});

test('programs of a submodule are not run, and its changes still count', async (t) => {
  const r = await repo(t);
  const sub = path.join(r.dir, 'deep', 'sub');
  await make(sub);
  await sh(r.dir, 'add', 'deep/sub');
  await sh(r.dir, 'commit', '-m', 'sub');
  await sh(sub, 'config', 'core.fsmonitor', r.program);
  await withFilter(sub, 'y', r.program);
  assert.equal((await scanRunsNothing(r)).dirty, 0);
  await fs.writeFile(path.join(sub, 'a.txt'), 'changed\n');
  assert.equal((await scanRunsNothing(r)).dirty, 1);
  // Asked from a folder inside the repository, the submodule is still found.
  await fs.mkdir(path.join(r.dir, 'other'));
  await git(path.join(r.dir, 'other'), 'status', '--porcelain=v2');
  assert.equal(await exists(r.mark), false);
});
