'use strict';
// Starts the AEM MCP server (plain Node, so it also runs where bash is absent).
// Instances come from, in order:
//   1. AEM_INSTANCES in the shell environment (Claude Code, Copilot CLI, ...)
//   2. the plugin's `aem_instances` userConfig option (Claude Code only; it
//      reaches this process as DX_USERCFG_AEM_INSTANCES via the .mcp.json env)
// Format: name:host:user:pass, comma-separated. Never logged.
// With neither set, the server starts without -I and uses its own defaults
// (http://localhost:4502, admin/admin).
const { spawn } = require('child_process');

const AEM_MCP_VERSION = '1.7.3'; // keep in sync: scripts/validate-structure.sh checks every copy

// Unset, empty, an unexpanded ADO macro "$(X)" or an unexpanded "${...}"
// (hosts that ignore userConfig, e.g. Copilot CLI) all count as not set.
function usable(v) {
  return typeof v === 'string' && v.trim() !== '' && !/^\$[({]/.test(v.trim());
}

function resolveInstances(env) {
  if (usable(env.AEM_INSTANCES)) return env.AEM_INSTANCES;
  if (usable(env.DX_USERCFG_AEM_INSTANCES)) return env.DX_USERCFG_AEM_INSTANCES;
  return '';
}

function buildArgs(instances) {
  const args = ['-y', `aem-mcp-server@${AEM_MCP_VERSION}`, '-t', 'stdio'];
  if (instances) args.push('-I', instances);
  return args;
}

function main() {
  const instances = resolveInstances(process.env);
  if (!instances) {
    console.error('AEM MCP: no instances configured (AEM_INSTANCES or the aem_instances plugin option) — using the server defaults (localhost:4502).');
  }
  const win = process.platform === 'win32';
  const args = buildArgs(instances).map((a) => (win ? `"${a}"` : a));
  const child = spawn(win ? 'npx.cmd' : 'npx', args, { stdio: 'inherit', shell: win });
  child.on('error', (e) => { console.error(`AEM MCP: cannot start npx: ${e.message}`); process.exit(1); });
  child.on('exit', (code, sig) => process.exit(code === null ? (sig ? 1 : 0) : code));
}

if (require.main === module) main();
module.exports = { usable, resolveInstances, buildArgs, AEM_MCP_VERSION };
