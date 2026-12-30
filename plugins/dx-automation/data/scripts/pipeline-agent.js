/**
 * Universal pipeline runner using Claude Agent SDK.
 * Plain Node.js — no TypeScript, no tsx dependency.
 *
 * Usage:
 *   node pipeline-agent.js "<prompt>"
 *
 * Environment variables:
 *   ANTHROPIC_API_KEY     - required
 *   ADO_MCP_AUTH_TOKEN    - enables ADO MCP server with token auth
 *   ADO_MCP_VERSION       - @azure-devops/mcp version, default: 2.10.0
 *   ADO_MCP_DOMAINS       - comma-separated ADO MCP tool domains, default:
 *                           core,work,work-items,search,repositories,wiki
 *                           ("all" loads every domain)
 *   AEM_INSTANCES          - enables AEM MCP server (e.g. local:http://localhost:4502:admin:admin,qa:https://qa-host:user:pass).
 *                           Remote entries need user:pass: SSO cannot work in a pipeline
 *   AEM_AUTHOR_URL         - (pipeline) AEM author URL — composed into AEM_INSTANCES if AEM_INSTANCES is not set
 *   AEM_USER / AEM_PASS    - (pipeline) AEM credentials — composed into AEM_INSTANCES if AEM_INSTANCES is not set
 *   MAX_TURNS             - default: 30
 *   TIMEOUT_MINUTES       - default: 60 (kills process after N minutes)
 *   ALLOWED_TOOLS         - comma-separated, default: Skill,Read,Glob,Grep,Agent
 *                           ToolSearch is always added (subagents need it).
 *                           MCP wildcards are auto-added for configured servers.
 *   CLAUDE_MODEL          - optional model override
 *   PLUGIN_BASE_DIR       - path to plugins dir, default: ./dx-aem-flow/plugins
 */

const { query } = require("@anthropic-ai/claude-agent-sdk");
const fs = require("fs");
const path = require("path");

// --- Args ---
const prompt = process.argv[2];
if (!prompt) {
  process.stderr.write("Usage: pipeline-agent.js <prompt>\n");
  process.exit(1);
}

const maxTurns = parseInt(process.env.MAX_TURNS || "30", 10);
const timeoutMinutes = parseInt(process.env.TIMEOUT_MINUTES, 10) || 60;
// Trim each entry: pipelines write ALLOWED_TOOLS as a folded YAML scalar (`>-`),
// which joins lines with a space, and the SDK passes entries through untrimmed.
const allowedTools = (process.env.ALLOWED_TOOLS || "Skill,Read,Glob,Grep,Agent")
  .split(",").map((s) => s.trim()).filter(Boolean);

// Always include ToolSearch — subagents need it to discover deferred tools
if (!allowedTools.includes("ToolSearch")) allowedTools.push("ToolSearch");

// --- Timeout ---
const timeoutMs = timeoutMinutes * 60 * 1000;
const timer = setTimeout(() => {
  process.stderr.write(`\n--- timeout: killed after ${timeoutMinutes} minutes ---\n`);
  process.exit(2);
}, timeoutMs);
timer.unref();

// --- Discover plugins ---
const pluginBaseDir = process.env.PLUGIN_BASE_DIR || "./dx-aem-flow/plugins";
const pluginNames = ["dx-core", "dx-aem", "dx-automation"];
const plugins = pluginNames
  .map((name) => path.resolve(pluginBaseDir, name))
  .filter((p) => fs.existsSync(p))
  .map((p) => ({ type: "local", path: p }));

// --- MCP servers ---
const mcpServers = {};
// Pinned: `npx -y` without a version pulls whatever is latest at run time, so an
// upstream tool rename or a new write tool reaches every pipeline unreviewed.
// Override per run with the ADO_MCP_VERSION pipeline variable.
const ADO_MCP_VERSION = process.env.ADO_MCP_VERSION || "2.10.0";
// Without `-d` the server loads every domain, so each pipeline (which allows
// mcp__ado__*) can also run builds (pipelines), edit test plans and read
// advanced-security alerts. No skill uses those three; the default drops them.
// `core` stays: the ADO MCP README says to always include it. Invalid names are
// logged and skipped by the server; if none is valid it loads all. TODO #233.
// Each domain must be its own argv entry: `domains` is a yargs array option, so
// one "a,b,c" string reaches the server as a single invalid name and it falls
// back to ALL domains — silently. `-d` goes last because an array option also
// swallows any positional that follows it.
const ADO_MCP_DOMAINS = (process.env.ADO_MCP_DOMAINS || "core,work,work-items,search,repositories,wiki")
  .split(/[\s,]+/).filter(Boolean);
if (process.env.ADO_MCP_AUTH_TOKEN) {
  mcpServers.ado = {
    command: "npx",
    args: ["-y", `@azure-devops/mcp@${ADO_MCP_VERSION}`, process.env.ADO_ORG_NAME || "myorg", "--authentication", "envvar", "-d", ...ADO_MCP_DOMAINS],
    env: { ADO_MCP_AUTH_TOKEN: process.env.ADO_MCP_AUTH_TOKEN },
  };
}
// Build AEM_INSTANCES from individual vars (pipeline) or use pre-composed value (local dev)
// ADO passes an undefined variable as the literal "$(NAME)": treat it as not set.
const adoVar = (name) => {
  const v = (process.env[name] || "").trim();
  return /^\$\(.*\)$/.test(v) ? "" : v;
};
let aemInstances = adoVar("AEM_INSTANCES");
if (!aemInstances && adoVar("AEM_AUTHOR_URL") && adoVar("AEM_USER")) {
  aemInstances = `qa:${adoVar("AEM_AUTHOR_URL")}:${adoVar("AEM_USER")}:${adoVar("AEM_PASS")}`;
}
// Names of the remote entries without user:pass. aem-mcp-server would open a
// browser for SSO on those, and nobody can sign in on a build agent.
// Entry: name:host[:port][:user:pass]; localhost without a login is admin/admin.
function entriesWithoutLogin(instances) {
  return instances.split(",").map((s) => s.trim()).filter(Boolean).filter((entry) => {
    const rest = entry.slice(entry.indexOf(":") + 1);
    const m = /^(?:https?:\/\/)?([^:/]+)[^:]*(?::\d+)?(?::([^:]+):(.+))?$/.exec(rest);
    // A bare "http(s)" as host means the entry did not fit, e.g. user without password
    if (m && m[2] && !/^https?$/i.test(m[1])) return false;
    return !(m && /^(localhost|127\.[\d.]+)$/i.test(m[1]));
  }).map((entry) => entry.split(":")[0]);
}
if (aemInstances) {
  const noLogin = entriesWithoutLogin(aemInstances);
  const forced = adoVar("AEM_AUTH").toLowerCase() === "browser";
  if (noLogin.length || forced) {
    process.stderr.write(
      (forced ? "ERROR: AEM_AUTH=browser (SSO) does not work in a pipeline.\n"
        : `ERROR: AEM instance without user:pass: ${noLogin.join(", ")}.\n`) +
      "  SSO needs a browser sign-in, which a build agent cannot do.\n" +
      "  Set AEM_INSTANCES as name:https://host:user:pass for every remote instance (secret pipeline variable).\n");
    process.exit(1);
  }
  mcpServers.AEM = {
    command: "npx",
    args: ["-y", "aem-mcp-server@1.10.0", "-t", "stdio", "-I", aemInstances],
  };
}

// --- Auto-allow MCP tools for configured servers ---
// SDK requires explicit allowedTools for MCP (unlike CLI which bypasses).
// Add wildcard for each configured server + plugin MCP servers.
for (const name of Object.keys(mcpServers)) {
  const wildcard = `mcp__${name}__*`;
  if (!allowedTools.includes(wildcard)) allowedTools.push(wildcard);
}
// Plugin MCP servers get prefixed as mcp__plugin_<plugin>_<server>__*
// Allow all plugin MCP tools with a broad wildcard
if (plugins.length > 0) {
  const pluginWildcard = "mcp__plugin_*";
  if (!allowedTools.includes(pluginWildcard)) allowedTools.push(pluginWildcard);
}

// --- Logging ---
const log = process.stderr;

let totalIn = 0;
let totalOut = 0;
let totalCacheRead = 0;
let totalCacheWrite = 0;

// --- Per-skill token tracking ---
const skillTokens = {}; // { skillName: { in, out, cacheRead, cacheWrite, turns } }
let currentSkill = null; // name of skill currently executing (null = main agent)
let turnNumber = 0;

function getSkillBucket(name) {
  if (!skillTokens[name]) skillTokens[name] = { in: 0, out: 0, cacheRead: 0, cacheWrite: 0, turns: 0 };
  return skillTokens[name];
}

function trackTurnTokens(usage) {
  if (!usage) return;
  const inp = usage.input_tokens || 0;
  const out = usage.output_tokens || 0;
  const cr = usage.cache_read_input_tokens || 0;
  const cw = usage.cache_creation_input_tokens || 0;

  totalIn += inp;
  totalOut += out;
  totalCacheRead += cr;
  totalCacheWrite += cw;
  turnNumber++;

  // Attribute to current skill or "main"
  const bucket = getSkillBucket(currentSkill || "(main)");
  bucket.in += inp;
  bucket.out += out;
  bucket.cacheRead += cr;
  bucket.cacheWrite += cw;
  bucket.turns++;

  // Log per-turn token usage (compact)
  const label = currentSkill ? `[turn ${turnNumber} | ${currentSkill}]` : `[turn ${turnNumber}]`;
  log.write(`${prefix()}${label} ${fmtTokens(inp, out, cr, cw)}\n`);
}

function fmtTokens(inp, out, cr, cw) {
  const parts = [`${inp.toLocaleString()}in`, `${out.toLocaleString()}out`];
  if (cr) parts.push(`${cr.toLocaleString()}cached`);
  if (cw) parts.push(`${cw.toLocaleString()}cache-write`);
  return parts.join(" + ");
}

function printTokenBreakdown() {
  const entries = Object.entries(skillTokens).sort((a, b) => b[1].in - a[1].in);
  if (entries.length === 0) return;

  log.write("\n--- token breakdown by skill ---\n");
  const hdr = "Skill".padEnd(35) + "Input".padStart(12) + "Output".padStart(10) + "Cached".padStart(12) + "Turns".padStart(7);
  log.write(hdr + "\n");
  log.write("-".repeat(hdr.length) + "\n");
  for (const [name, t] of entries) {
    log.write(
      name.padEnd(35) +
      t.in.toLocaleString().padStart(12) +
      t.out.toLocaleString().padStart(10) +
      t.cacheRead.toLocaleString().padStart(12) +
      String(t.turns).padStart(7) +
      "\n"
    );
  }
  log.write("-".repeat(hdr.length) + "\n");
}

function formatToolInput(name, input) {
  if (!input) return "";
  if (name === "Skill") return [input.skill, input.args].filter(Boolean).join(" ");
  if (name === "Agent") {
    const p = input.prompt || input.task || "";
    return p.length > 120 ? p.slice(0, 120) + "..." : p;
  }
  if (name === "Read") return input.file_path || "";
  if (name === "Write" || name === "Edit") return input.file_path || "";
  if (name === "Glob") return input.pattern || "";
  if (name === "Grep") {
    const parts = [input.pattern];
    if (input.path) parts.push(`in ${input.path}`);
    return parts.join(" ");
  }
  if (name === "ToolSearch") return input.query || "";
  if (name === "Bash" || (typeof name === "string" && name.startsWith("Bash("))) {
    const cmd = input.command || "";
    return cmd.length > 120 ? cmd.slice(0, 120) + "..." : cmd;
  }
  // MCP tools — show compact JSON
  if (name.startsWith("mcp__")) {
    const short = name.replace(/^mcp__ado__/, "ado/").replace(/^mcp__/, "");
    const json = JSON.stringify(input);
    return `[${short}] ${json.length > 100 ? json.slice(0, 100) + "..." : json}`;
  }
  const json = JSON.stringify(input);
  return json.length > 120 ? json.slice(0, 120) + "..." : json;
}

// --- Streaming state ---
let currentToolName = null;
let currentToolInput = "";
let isSubagent = false; // tracks if current stream_event is from a subagent
let messageCount = 0;
let lastLogTime = Date.now();

// Set of tool_use IDs we've already logged via stream_event (to avoid double-logging)
const streamedToolIds = new Set();

// Track final-text verdict so the pipeline can fail when the agent's Return
// block says fail/warn. The skill's contract emits:
//   verdict: pass | warn | fail
// in its closing message. We tail the last assistant text chunks and match
// the first such line.
let lastAssistantText = "";
function captureAssistantText(text) {
  if (!text) return;
  lastAssistantText += text;
  // Keep the buffer bounded — the verdict is always near the end.
  if (lastAssistantText.length > 16000) {
    lastAssistantText = lastAssistantText.slice(-16000);
  }
}
function detectVerdict() {
  if (!lastAssistantText) return null;
  const match = lastAssistantText.match(/^\s*verdict:\s*(pass|warn|fail)\b/im);
  return match ? match[1].toLowerCase() : null;
}

// ToolSearch loop detection — catch agents stuck searching for unavailable tools
let consecutiveToolSearches = 0;
const MAX_CONSECUTIVE_TOOL_SEARCHES = 6;

function prefix() {
  return isSubagent ? "  " : "";
}

// Heartbeat — prints a status line every 60s of silence so ADO knows we're alive
const heartbeat = setInterval(() => {
  const silenceSec = Math.round((Date.now() - lastLogTime) / 1000);
  if (silenceSec >= 55) {
    log.write(`[heartbeat] alive, ${messageCount} messages, ${silenceSec}s since last log\n`);
    lastLogTime = Date.now();
  }
}, 60000);
heartbeat.unref();

function flushTool() {
  if (!currentToolName) return;
  let inp = "";
  let parsed = null;
  try {
    if (currentToolInput) {
      parsed = JSON.parse(currentToolInput);
      inp = formatToolInput(currentToolName, parsed);
    }
  } catch (_) {
    // partial JSON — show raw truncated
    inp = currentToolInput.length > 80 ? currentToolInput.slice(0, 80) + "..." : currentToolInput;
  }
  log.write(inp ? `${prefix()}-> ${currentToolName}: ${inp}\n` : `${prefix()}-> ${currentToolName}\n`);

  // Track Skill start for token attribution
  if (currentToolName === "Skill" && parsed && parsed.skill) {
    currentSkill = parsed.skill;
  }

  // Track consecutive ToolSearch calls — detect agents stuck in search loops
  if (currentToolName === "ToolSearch") {
    consecutiveToolSearches++;
    if (consecutiveToolSearches >= MAX_CONSECUTIVE_TOOL_SEARCHES) {
      log.write(`\n--- error: ToolSearch loop detected (${consecutiveToolSearches} consecutive searches). MCP server likely failed to start. Check ADO_MCP_AUTH_TOKEN and MCP server config. ---\n`);
      clearTimeout(timer);
      clearInterval(heartbeat);
      process.exit(1);
    }
  } else {
    consecutiveToolSearches = 0;
  }

  currentToolName = null;
  currentToolInput = "";
}

// --- Startup info ---
log.write(`[sdk] prompt: ${prompt}\n`);
log.write(`[sdk] plugins: ${plugins.map((p) => path.basename(p.path)).join(", ") || "none"}\n`);
log.write(`[sdk] mcp: ${Object.keys(mcpServers).join(", ") || "none"}\n`);
log.write(`[sdk] maxTurns: ${maxTurns}, timeout: ${timeoutMinutes}m, tools: ${allowedTools.join(",")}\n`);

// --- Build options ---
const options = {
  cwd: process.cwd(),
  settingSources: ["user", "project"],
  maxTurns,
  allowedTools,
  plugins,
  mcpServers,
  permissionMode: "bypassPermissions",
  allowDangerouslySkipPermissions: true,
  includePartialMessages: true,
};
if (process.env.CLAUDE_MODEL) {
  options.model = process.env.CLAUDE_MODEL;
}

// --- Run ---
(async () => {
  let gotResult = false;

  try {
    for await (const message of query({ prompt, options })) {
      const type = message.type;
      messageCount++;
      lastLogTime = Date.now();

      // Track subagent context
      if (message.parent_tool_use_id) {
        isSubagent = true;
      } else if (type !== "stream_event") {
        isSubagent = false;
      }

      if (type === "system") {
        const sub = message.subtype;
        if (sub === "init") {
          const version = message.claude_code_version || message.claudeCodeVersion || "?";
          const model = message.model || "?";
          log.write(`\n${prefix()}=== Claude Code v${version} | ${model} ===\n\n`);
        }

      } else if (type === "stream_event") {
        const event = message.event;
        if (!event) continue;

        // Track subagent from stream events
        if (message.parent_tool_use_id) isSubagent = true;

        if (event.type === "content_block_start") {
          // Flush any pending tool before starting a new block
          flushTool();
          const block = event.content_block;
          if (block && block.type === "tool_use") {
            currentToolName = block.name;
            currentToolInput = "";
            if (block.id) streamedToolIds.add(block.id);
            // Note: Skill name tracking happens in flushTool after JSON is complete
          }
        } else if (event.type === "content_block_delta") {
          const delta = event.delta;
          if (delta && delta.type === "text_delta") {
            // Flush any pending tool before text
            flushTool();
            log.write(prefix() + delta.text);
            // Capture top-level assistant text (not subagent text) so we can
            // detect the final `verdict: ...` line emitted by the skill.
            if (!isSubagent) captureAssistantText(delta.text);
          } else if (delta && delta.type === "input_json_delta") {
            currentToolInput += delta.partial_json || "";
          }
        } else if (event.type === "content_block_stop") {
          flushTool();
        } else if (event.type === "message_delta") {
          trackTurnTokens(event.usage);
        }

      } else if (type === "assistant") {
        const inner = message.message || {};
        const usage = inner.usage;
        if (usage && !options.includePartialMessages) {
          trackTurnTokens(usage);
        }
        // Detect rate_limit or other SDK-level errors on assistant messages
        if (message.error) {
          log.write(`${prefix()}!! assistant error: ${message.error}\n`);
        }

        // Log tool calls and text from assistant messages that weren't already streamed
        // This catches subagent activity that the SDK doesn't forward as stream_events
        const content = inner.content || [];
        for (const block of content) {
          if (block.type === "tool_use") {
            // Track Skill start for token attribution
            if (block.name === "Skill" && block.input && block.input.skill) {
              currentSkill = block.input.skill;
            }
            if (!streamedToolIds.has(block.id)) {
              const inp = formatToolInput(block.name, block.input);
              log.write(inp ? `${prefix()}-> ${block.name}: ${inp}\n` : `${prefix()}-> ${block.name}\n`);
            }
          } else if (block.type === "text") {
            const text = block.text || "";
            if (!streamedToolIds.size && message.parent_tool_use_id && text.trim()) {
              // Subagent text that wasn't streamed — show it
              log.write(prefix() + text + "\n");
            }
            // Always capture top-level assistant text for verdict detection
            // (in case includePartialMessages is off and we never saw deltas).
            if (!message.parent_tool_use_id) captureAssistantText(text);
          }
        }

      } else if (type === "tool_result") {
        // Skill finished — clear context so next turns attribute to main
        if (message.tool_name === "Skill" || (!message.parent_tool_use_id && currentSkill)) {
          currentSkill = null;
        }
        // Tool results — log errors/failures
        if (message.is_error || message.error) {
          const errText = message.error || (message.content && typeof message.content === "string" ? message.content : "");
          log.write(`${prefix()}!! tool error: ${errText.length > 200 ? errText.slice(0, 200) + "..." : errText}\n`);
        }

      } else if (type === "result") {
        gotResult = true;
        clearTimeout(timer);
        clearInterval(heartbeat);
        const turns = message.num_turns ?? "?";
        const cost = message.total_cost_usd != null
          ? `$${message.total_cost_usd.toFixed(4)}`
          : "$?";
        const status = message.subtype === "success" ? "done" : message.subtype || "unknown";

        // Use authoritative totals from result.usage
        const ru = message.usage;
        if (ru) {
          totalIn = ru.input_tokens || totalIn;
          totalOut = ru.output_tokens || totalOut;
          totalCacheRead = ru.cache_read_input_tokens || totalCacheRead;
          totalCacheWrite = ru.cache_creation_input_tokens || totalCacheWrite;
        }

        // Per-run cost alert
        const costLimit = parseFloat(process.env.COST_ALERT_USD || "4.00");
        if (message.total_cost_usd != null && message.total_cost_usd > costLimit) {
          log.write(`\n!! COST ALERT: run cost ${cost} exceeds $${costLimit.toFixed(2)} limit. Review token breakdown below.\n`);
        }

        printTokenBreakdown();
        log.write(
          `\n--- ${status}: ${turns} turns, ${cost}, ${fmtTokens(totalIn, totalOut, totalCacheRead, totalCacheWrite)} ---\n`
        );

        if (message.subtype !== "success") {
          process.exit(1);
        }

        // Verdict-based exit: skills that declare a Return contract (e.g.
        // /dx-simple) emit `verdict: pass|warn|fail` in their final message.
        // Pipelines must fail when the agent reports a failed verdict, even
        // if the SDK itself terminated cleanly. `warn` exits 0 with a notice.
        const verdict = detectVerdict();
        if (verdict === "fail") {
          log.write(`\n!! verdict: fail — exiting non-zero so the pipeline reflects the agent outcome.\n`);
          process.exit(1);
        }
        if (verdict === "warn") {
          log.write(`\n!! verdict: warn — pipeline succeeds, review the agent report.\n`);
        }

      } else if (type === "rate_limit_event") {
        // SDK emits this on rate limit — log explicitly for diagnostics
        const info = message.rate_limit_info || {};
        log.write(`${prefix()}[rate-limit] status=${info.status || "?"}, resets=${info.resetsAt || "?"}, utilization=${info.utilization || "?"}\n`);

      } else {
        // Catch-all: log unknown message types so nothing is invisible
        const sub = message.subtype ? ` (${message.subtype})` : "";
        const pid = message.parent_tool_use_id ? " [subagent]" : "";
        log.write(`${prefix()}[${type}${sub}${pid}]\n`);
      }
    }
  } catch (err) {
    clearInterval(heartbeat);
    log.write(`\n--- error: ${err.message || err} ---\n`);
    process.exit(1);
  }

  clearTimeout(timer);
  clearInterval(heartbeat);

  if (!gotResult) {
    log.write("\n--- error: session ended without result message ---\n");
    process.exit(1);
  }
})();
