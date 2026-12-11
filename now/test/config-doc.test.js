import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { loadCatalog } from '../src/ai/catalog.js';
import { configKeys, configRename, configSet, configSetType, readFull, TOOLS } from '../src/config-doc.js';

function temp() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'dt-config-'));
  return {
    dir,
    settingsFile: path.join(dir, 'settings.json'),
    aiFile: path.join(dir, 'ai.json'),
  };
}

test('đọc full config, không có chuỗi khóa', async () => {
  const files = temp();
  fs.writeFileSync(files.aiFile, JSON.stringify({
    providers: [{ id: 'groq', apiKey: 'secret-value', apiKeyEnv: 'GROQ_KEY' }],
  }));
  const doc = await readFull({ ...files, fetchImpl: async () => { throw new Error('cổng tắt'); } });
  assert.equal(doc.gateway.port, 4400);
  assert.equal(doc.gateway.baseUrl, 'http://127.0.0.1:4400/v1');
  assert.equal(doc.mcp.url, 'http://127.0.0.1:4400/mcp');
  assert.equal(doc.language, 'en');
  assert.equal(doc.theme, 'system');
  assert.equal(doc.hotkeys.open.code, 'KeyT');
  assert.equal(doc.gatewayLive, false);
  const groq = doc.ai.providers.find((provider) => provider.id === 'groq');
  assert.equal(groq.apiKeyEnv, 'GROQ_KEY');
  assert.equal(groq.builtin, true);
  assert.equal(JSON.stringify(doc).includes('secret-value'), false);
  assert.equal(doc.ai.providers.some((provider) => Object.hasOwn(provider, 'apiKey')), false);
  const keys = configKeys(doc);
  assert.ok(keys.some((key) => key.type === 'keyName' && key.path.join('.') === 'ai.providers.groq.apiKeyEnv'));
  assert.ok(keys.some((key) => key.type === 'language'));
  assert.deepEqual(TOOLS, ['config_read', 'config_keys', 'config_rename', 'config_set_type', 'config_set']);
  fs.rmSync(files.dir, { recursive: true, force: true });
});

test('đổi tên biến khóa, từ chối đổi id nguồn gắn sẵn', async () => {
  const files = temp();
  const renamed = configRename({
    ...files,
    path: ['ai', 'providers', 'groq', 'apiKeyEnv'],
    name: 'GROQ_KEY',
  });
  assert.equal(renamed.ok, true);
  const doc = await readFull(files);
  assert.equal(doc.ai.providers.find((provider) => provider.id === 'groq').apiKeyEnv, 'GROQ_KEY');
  const kept = configRename({
    ...files,
    path: ['ai', 'providers', 'groq', 'id'],
    name: 'fast',
  });
  assert.equal(kept.status, 400);
  assert.match(kept.error, /không đổi id/);
  const after = loadCatalog(files.aiFile);
  assert.ok(after.providers.some((provider) => provider.id === 'groq'));
  assert.equal(after.providers.some((provider) => provider.id === 'fast'), false);
  fs.rmSync(files.dir, { recursive: true, force: true });
});

test('đổi loại một nguồn người dùng, và từ chối apiKey', async () => {
  const files = temp();
  fs.writeFileSync(files.aiFile, `${JSON.stringify({
    providers: [{
      id: 'box',
      mode: 'local',
      adapter: 'openai',
      baseUrl: 'http://127.0.0.1:9/v1',
      models: [],
    }],
  }, null, 2)}\n`);
  const before = fs.readFileSync(files.aiFile, 'utf8');
  const refused = configSet({
    ...files,
    path: ['gateway', 'port'],
    value: 4500,
    apiKey: 'secret-value',
  });
  assert.equal(refused.status, 400);
  assert.equal(fs.existsSync(files.settingsFile), false);
  assert.equal(fs.readFileSync(files.aiFile, 'utf8'), before);

  const typed = configSetType({
    ...files,
    path: ['ai', 'providers', 'box', 'mode'],
    type: 'key',
  });
  assert.equal(typed.ok, true);
  const doc = await readFull(files);
  const box = doc.ai.providers.find((provider) => provider.id === 'box');
  assert.equal(box.mode, 'key');
  assert.equal(box.apiKeyEnv, 'BOX_API_KEY');
  assert.equal(JSON.stringify(doc).includes('secret-value'), false);
  fs.rmSync(files.dir, { recursive: true, force: true });
});

test('đổi cổng ghi settings và báo process cần khởi động lại', async () => {
  const files = temp();
  const saved = configSet({ ...files, path: ['gateway', 'port'], value: 4500 });
  assert.equal(saved.ok, true);
  assert.equal(saved.restartRequired, 'gateway');
  const doc = await readFull(files);
  assert.equal(doc.gateway.port, 4500);
  assert.equal(doc.mcp.url, 'http://127.0.0.1:4500/mcp');
  const same = configSet({ ...files, path: ['gateway', 'port'], value: 4500 });
  assert.equal(same.restartRequired, null);
  const disk = JSON.parse(fs.readFileSync(files.settingsFile, 'utf8'));
  assert.equal(disk.hotkeys, undefined);
  assert.equal(disk.language, undefined);
  assert.equal(disk.mcp, undefined);
  fs.rmSync(files.dir, { recursive: true, force: true });
});

test('đổi id model gắn sẵn thì danh sách còn lại không mất', async () => {
  const files = temp();
  const renamed = configRename({
    ...files,
    path: ['ai', 'providers', 'groq', 'models', 'qwen/qwen3.8-27b', 'id'],
    name: 'qwen-local',
  });
  assert.equal(renamed.ok, true);
  const doc = await readFull(files);
  const ids = doc.ai.providers.find((provider) => provider.id === 'groq').models.map((model) => model.id);
  assert.deepEqual(ids, ['openai/gpt-oss-120b', 'openai/gpt-oss-20b', 'qwen-local']);
  fs.rmSync(files.dir, { recursive: true, force: true });
});
