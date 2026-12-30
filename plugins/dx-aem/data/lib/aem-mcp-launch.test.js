'use strict';
// Hermetic: a fake `npx` on PATH records its argv; nothing touches the network.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { usable, resolveInstances, resolveAuth, npxCommand } = require('./aem-mcp-launch.cjs');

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
  assert.strictEqual(resolveInstances({ AEM_INSTANCES: 'a:h:u:p', CLAUDE_PLUGIN_OPTION_AEM_INSTANCES: 'b:h:u:p' }), 'a:h:u:p');
  assert.strictEqual(resolveInstances({ CLAUDE_PLUGIN_OPTION_AEM_INSTANCES: 'b:h:u:p' }), 'b:h:u:p');
  assert.strictEqual(resolveInstances({ AEM_INSTANCES: '${user_config.x}', CLAUDE_PLUGIN_OPTION_AEM_INSTANCES: 'b:h:u:p' }), 'b:h:u:p');
});

test('launcher passes the exact pinned version and env instances', { skip: !posix }, () => {
  const r = run({ AEM_INSTANCES: 'local:http://localhost:4502:admin:admin' });
  assert.deepStrictEqual(r.argv, ['-y', 'aem-mcp-server@1.10.0', '-t', 'stdio', '-I', 'local:http://localhost:4502:admin:admin']);
});

test('launcher falls back to the userConfig value', { skip: !posix }, () => {
  const r = run({ CLAUDE_PLUGIN_OPTION_AEM_INSTANCES: 'qa:https://qa:u:p' });
  assert.deepStrictEqual(r.argv.slice(-2), ['-I', 'qa:https://qa:u:p']);
});

test('resolveAuth: default auto, env wins over the option, placeholders ignored', () => {
  assert.strictEqual(resolveAuth({}), 'auto');
  assert.strictEqual(resolveAuth({ CLAUDE_PLUGIN_OPTION_AEM_AUTH: '${user_config.aem_auth}' }), 'auto');
  assert.strictEqual(resolveAuth({ CLAUDE_PLUGIN_OPTION_AEM_AUTH: 'browser' }), 'browser');
  assert.strictEqual(resolveAuth({ AEM_AUTH: 'auto', CLAUDE_PLUGIN_OPTION_AEM_AUTH: 'browser' }), 'auto');
  assert.strictEqual(resolveAuth({ AEM_AUTH: ' Browser ' }), 'browser');
});

test('AEM_AUTH=browser passes --auth browser', { skip: !posix }, () => {
  const r = run({ AEM_AUTH: 'browser', AEM_INSTANCES: 'qa:https://qa.example.com' });
  assert.deepStrictEqual(r.argv.slice(2), ['-t', 'stdio', '--auth', 'browser', '-I', 'qa:https://qa.example.com']);
});

test('unknown auth mode: exits 1 and never starts the server', { skip: !posix }, () => {
  const r = run({ AEM_AUTH: 'sso', AEM_INSTANCES: 'qa:https://qa.example.com' });
  assert.strictEqual(r.status, 1);
  assert.strictEqual(r.argv, null);
  assert.match(r.stderr, /unknown auth mode "sso"/);
});

test('nothing configured: warns and starts without -I (server defaults)', { skip: !posix }, () => {
  const r = run({ CLAUDE_PLUGIN_OPTION_AEM_INSTANCES: '${user_config.aem_instances}' });
  assert.deepStrictEqual(r.argv, ['-y', 'aem-mcp-server@1.10.0', '-t', 'stdio']);
  assert.match(r.stderr, /no instances configured/);
});

test('windows: runs npx-cli.js with node, no shell, args untouched', () => {
  const pw = 'a:http://h:u:p"w%PATH%^&x';
  const r = npxCommand(true, ['-I', pw], 'C:\\node\\node.exe', () => true);
  assert.strictEqual(r.shell, false);
  assert.strictEqual(r.cmd, 'C:\\node\\node.exe');
  assert.strictEqual(r.args[r.args.length - 1], pw);
  assert.match(r.args[0], /npx-cli\.js$/);
});

test('windows without npx-cli.js: refuses cmd.exe-unsafe values, quotes safe ones', () => {
  assert.throws(() => npxCommand(true, ['-I', 'a&b'], 'C:\\node\\node.exe', () => false), /cmd\.exe/);
  const ok = npxCommand(true, ['-I', 'a:h:u:p'], 'C:\\node\\node.exe', () => false);
  assert.strictEqual(ok.shell, true);
  assert.deepStrictEqual(ok.args, ['"-I"', '"a:h:u:p"']);
});

test('SIGTERM to the launcher reaches the child', { skip: !posix }, async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'aem-sig-'));
  const mark = path.join(dir, 'got-term');
  const ready = path.join(dir, 'ready');
  fs.writeFileSync(path.join(dir, 'npx'),
    `#!/bin/sh\ntrap 'echo 1 > "${mark}"; exit 0' TERM\necho 1 > "${ready}"\nsleep 30 &\nwait $!\n`, { mode: 0o755 });
  const child = require('child_process').spawn(process.execPath, [LAUNCHER], {
    env: { PATH: `${dir}${path.delimiter}${process.env.PATH}`, HOME: dir },
    stdio: 'ignore',
  });
  const exited = new Promise((res) => child.on('exit', (code, sig) => res({ code, sig })));
  for (let i = 0; i < 100 && !fs.existsSync(ready); i++) await new Promise((r) => setTimeout(r, 50));
  assert.ok(fs.existsSync(ready), 'fake npx did not start');
  child.kill('SIGTERM');
  const res = await Promise.race([exited, new Promise((r) => setTimeout(() => r('timeout'), 5000))]);
  assert.notStrictEqual(res, 'timeout', 'launcher did not exit');
  assert.ok(fs.existsSync(mark), 'child never received SIGTERM');
  fs.rmSync(dir, { recursive: true, force: true });
});
