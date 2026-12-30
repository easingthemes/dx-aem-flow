'use strict';
// Starts the AEM MCP server (plain Node, so it also runs where bash is absent).
// Instances come from, in order:
//   1. AEM_INSTANCES in the shell environment (Claude Code, Copilot CLI, ...)
//   2. the plugin's `aem_instances` userConfig option (Claude Code only; it
//      reaches this process as CLAUDE_PLUGIN_OPTION_AEM_INSTANCES via the .mcp.json env)
// Format: name:host:user:pass, comma-separated. Never logged.
// Auth mode comes from AEM_AUTH, then the `aem_auth` option, same order:
//   auto (default) = per instance: user/pass when the entry has them, admin/admin
//   for localhost without them, browser SSO for any other host (name:https://host).
//   browser = SSO for ALL instances, user:pass is ignored.
// With neither set, the server starts without -I and uses its own defaults
// (http://localhost:4502, admin/admin).
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

const AEM_MCP_VERSION = '1.10.0'; // keep in sync: scripts/validate-structure.sh checks every copy

// Unset, empty, an unexpanded ADO macro "$(X)" or an unexpanded "${...}"
// (hosts that ignore userConfig, e.g. Copilot CLI) all count as not set.
function usable(v) {
  return typeof v === 'string' && v.trim() !== '' && !/^\$[({]/.test(v.trim());
}

function resolveInstances(env) {
  if (usable(env.AEM_INSTANCES)) return env.AEM_INSTANCES;
  if (usable(env.CLAUDE_PLUGIN_OPTION_AEM_INSTANCES)) return env.CLAUDE_PLUGIN_OPTION_AEM_INSTANCES;
  return '';
}

function resolveAuth(env) {
  const raw = [env.AEM_AUTH, env.CLAUDE_PLUGIN_OPTION_AEM_AUTH].find(usable);
  const mode = raw === undefined ? 'auto' : raw.trim().toLowerCase();
  if (mode !== 'auto' && mode !== 'browser') {
    throw new Error(`unknown auth mode "${mode}" (AEM_AUTH or the aem_auth plugin option) — use "auto" (per instance) or "browser" (SSO for all)`);
  }
  return mode;
}

function buildArgs(instances, auth = 'auto') {
  const args = ['-y', `aem-mcp-server@${AEM_MCP_VERSION}`, '-t', 'stdio'];
  if (auth === 'browser') args.push('--auth', 'browser');
  if (instances) args.push('-I', instances);
  return args;
}

// How to start npx. On Windows npx is a .cmd shim, and running it needs cmd.exe,
// which re-parses the command line (a password with " % ^ & can be cut, expanded
// or split). So run npm's npx-cli.js with node directly: no shell, no parsing.
// Only if that file is missing fall back to the shim, and refuse values cmd.exe
// would reinterpret.
function npxCommand(win, args, execPath = process.execPath, exists = fs.existsSync) {
  if (!win) return { cmd: 'npx', args, shell: false };
  const cli = path.join(path.dirname(execPath), 'node_modules', 'npm', 'bin', 'npx-cli.js');
  if (exists(cli)) return { cmd: execPath, args: [cli, ...args], shell: false };
  const bad = args.find((a) => /["%^&|<>\r\n]/.test(a));
  if (bad !== undefined) {
    throw new Error('npm\'s npx-cli.js was not found next to node, and a value contains characters cmd.exe would misread (" % ^ & | < >)');
  }
  return { cmd: 'npx.cmd', args: args.map((a) => `"${a}"`), shell: true };
}

function main() {
  const instances = resolveInstances(process.env);
  if (!instances) {
    console.error('AEM MCP: no instances configured (AEM_INSTANCES or the aem_instances plugin option) — using the server defaults (localhost:4502).');
  }
  let run;
  try { run = npxCommand(process.platform === 'win32', buildArgs(instances, resolveAuth(process.env))); } catch (e) {
    console.error(`AEM MCP: ${e.message}`);
    process.exit(1);
  }
  const child = spawn(run.cmd, run.args, { stdio: 'inherit', shell: run.shell });
  // No exec here, so pass stop signals on: otherwise npx / the server can outlive us.
  for (const sig of ['SIGTERM', 'SIGINT', 'SIGHUP']) {
    process.on(sig, () => { if (!child.killed) child.kill(sig); });
  }
  child.on('error', (e) => { console.error(`AEM MCP: cannot start npx: ${e.message}`); process.exit(1); });
  child.on('exit', (code, sig) => process.exit(code === null ? (sig ? 128 : 0) : code));
}

if (require.main === module) main();
module.exports = { usable, resolveInstances, resolveAuth, buildArgs, npxCommand, AEM_MCP_VERSION };
