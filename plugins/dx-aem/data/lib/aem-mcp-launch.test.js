'use strict';
// Hermetic: a fake `npx` on PATH records its argv; nothing touches the network.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { usable, resolveInstances } = require('./aem-mcp-launch.cjs');

const LAUNCHER = path.join(__dirname, 'aem-mcp-launch.cjs');
const posix = process.platform !== 'win32';

function run(env) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'aem-launch-'));
  const out = path.join(dir, 'argv.txt');
  fs.writeFileSync(path.join(dir, 'npx'), `#!/bin/sh\nprintf '%s\\n' "$@" > "${out}"\n`, { mode: 0o755 });
  const r = spawnSync(process.execPath, [LAUNCHER], {
    env: { PATH: `${dir}${path.delimiter}${process.env.PATH}`, HOME: dir, ...env },
    encoding: 'utf8',
  });
  const argv = fs.existsSync(out) ? fs.readFileSync(out, 'utf8').trim().split('\n') : null;
  fs.rmSync(dir, { recursive: true, force: true });
  return { ...r, argv };
}

test('usable: unset, empty and unexpanded placeholders are not usable', () => {
  for (const v of [undefined, '', '  ', '${user_config.aem_instances}', '$(AEM_INSTANCES)']) {
    assert.strictEqual(usable(v), false, String(v));
  }
  assert.strictEqual(usable('local:http://localhost:4502:admin:admin'), true);
});

test('resolveInstances: env wins over the userConfig value', () => {
  assert.strictEqual(resolveInstances({ AEM_INSTANCES: 'a:h:u:p', DX_USERCFG_AEM_INSTANCES: 'b:h:u:p' }), 'a:h:u:p');
  assert.strictEqual(resolveInstances({ DX_USERCFG_AEM_INSTANCES: 'b:h:u:p' }), 'b:h:u:p');
  assert.strictEqual(resolveInstances({ AEM_INSTANCES: '${user_config.x}', DX_USERCFG_AEM_INSTANCES: 'b:h:u:p' }), 'b:h:u:p');
});

test('launcher passes the exact pinned version and env instances', { skip: !posix }, () => {
  const r = run({ AEM_INSTANCES: 'local:http://localhost:4502:admin:admin' });
  assert.deepStrictEqual(r.argv, ['-y', 'aem-mcp-server@1.7.3', '-t', 'stdio', '-I', 'local:http://localhost:4502:admin:admin']);
});

test('launcher falls back to the userConfig value', { skip: !posix }, () => {
  const r = run({ DX_USERCFG_AEM_INSTANCES: 'qa:https://qa:u:p' });
  assert.deepStrictEqual(r.argv.slice(-2), ['-I', 'qa:https://qa:u:p']);
});

test('nothing configured: warns and starts without -I (server defaults)', { skip: !posix }, () => {
  const r = run({ DX_USERCFG_AEM_INSTANCES: '${user_config.aem_instances}' });
  assert.deepStrictEqual(r.argv, ['-y', 'aem-mcp-server@1.7.3', '-t', 'stdio']);
  assert.match(r.stderr, /no instances configured/);
});
