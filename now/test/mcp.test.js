import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { start } from '../mcp/server.js';

async function post(port, body) {
  const res = await fetch(`http://127.0.0.1:${port}/mcp`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      accept: 'application/json, text/event-stream',
    },
    body: JSON.stringify(body),
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* SSE */ }
  if (!json) {
    const data = text.split('\n').filter((line) => line.startsWith('data: ')).pop();
    if (data) json = JSON.parse(data.slice(6));
  }
  return { status: res.status, json, text };
}

test('MCP liệt kê đúng năm tool và từ chối apiKey', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'dt-mcp-'));
  const settingsFile = path.join(dir, 'settings.json');
  const aiFile = path.join(dir, 'ai.json');
  const mcp = await start({ port: 0, settingsFile, aiFile });
  try {
    const init = await post(mcp.port, {
      jsonrpc: '2.0',
      id: 1,
      method: 'initialize',
      params: {
        protocolVersion: '2025-03-26',
        capabilities: {},
        clientInfo: { name: 'test', version: '0' },
      },
    });
    assert.equal(init.status, 200, init.text);
    assert.equal(init.json.result.serverInfo.name, 'dev-toolkit-config');

    const list = await post(mcp.port, { jsonrpc: '2.0', id: 2, method: 'tools/list' });
    assert.equal(list.status, 200, list.text);
    assert.deepEqual(list.json.result.tools.map((tool) => tool.name), [
      'config_read', 'config_keys', 'config_rename', 'config_set_type', 'config_set',
    ]);

    const refused = await post(mcp.port, {
      jsonrpc: '2.0',
      id: 3,
      method: 'tools/call',
      params: {
        name: 'config_set',
        arguments: {
          path: ['hotkeys', 'open'],
          value: { apiKey: 'secret-value', keyCode: 17, mods: 6144, code: 'KeyT', label: '⌃⌥T', symbol: '⌃⌥' },
        },
      },
    });
    assert.equal(refused.status, 200, refused.text);
    const payload = refused.json.result;
    assert.equal(payload.isError, true);
    assert.match(payload.content[0].text, /khóa/);
    assert.equal(fs.existsSync(settingsFile), false);
  } finally {
    await mcp.close();
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
