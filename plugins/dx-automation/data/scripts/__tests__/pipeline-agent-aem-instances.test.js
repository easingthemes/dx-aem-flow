// pipeline-agent-aem-instances.test.js — SSO cannot work on a build agent, so a
// remote AEM instance without user:pass must stop the run before anything starts.
// Runs the real pipeline-agent.js with a stub SDK: no API call, no network.

const { test } = require("node:test");
const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const AGENT = path.join(__dirname, "..", "pipeline-agent.js");

function run(env) {
  const stub = fs.mkdtempSync(path.join(os.tmpdir(), "sdk-stub-"));
  const dir = path.join(stub, "node_modules", "@anthropic-ai", "claude-agent-sdk");
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, "package.json"), '{"name":"@anthropic-ai/claude-agent-sdk","main":"index.js"}');
  fs.writeFileSync(path.join(dir, "index.js"),
    'exports.query = ({ options }) => { process.stdout.write("AEM=" + JSON.stringify((options.mcpServers.AEM || {}).args || null) + "\\n"); process.exit(0); };');
  try {
    const r = spawnSync(process.execPath, [AGENT, "hi"], {
      env: { PATH: process.env.PATH, HOME: stub, NODE_PATH: path.join(stub, "node_modules"), ...env },
      encoding: "utf8", timeout: 30000,
    });
    const line = (r.stdout || "").split("\n").find((l) => l.startsWith("AEM="));
    return { status: r.status, stderr: r.stderr, args: line && JSON.parse(line.slice(4)) };
  } finally {
    fs.rmSync(stub, { recursive: true, force: true });
  }
}

for (const ok of [
  "qa:https://qa.example.com:user:pass",
  "qa:https://qa.example.com:8443:user:p:a:ss",
  "qa:qa.example.com:4502:user:pass",
  "local:http://localhost:4502",
  "local:localhost:4502,qa:https://qa.example.com:user:pass",
]) {
  test(`starts: ${ok}`, () => {
    const r = run({ AEM_INSTANCES: ok });
    assert.equal(r.status, 0, r.stderr);
    assert.equal(r.args.at(-1), ok);
  });
}

for (const [bad, name] of [
  ["qa:https://qa.example.com", "qa"],
  ["qa:https://qa.example.com:8443", "qa"],
  ["qa:https://qa.example.com:user", "qa"],
  ["qa:http://localhost.example.com:4502", "qa"],
  ["local:http://localhost:4502:admin:s3cret,uat:https://uat.example.com", "uat"],
]) {
  test(`stops: ${bad}`, () => {
    const r = run({ AEM_INSTANCES: bad });
    assert.equal(r.status, 1);
    assert.equal(r.args, undefined);
    assert.match(r.stderr, new RegExp(`without user:pass: ${name}\\.`));
    assert.ok(!r.stderr.includes("s3cret"));
  });
}

test("composed from AEM_AUTHOR_URL: an empty AEM_PASS stops the run", () => {
  const url = { AEM_AUTHOR_URL: "https://qa.example.com", AEM_USER: "u" };
  assert.equal(run(url).status, 1);
  assert.equal(run({ ...url, AEM_PASS: "p" }).args.at(-1), "qa:https://qa.example.com:u:p");
});

test("AEM_AUTH=browser stops the run", () => {
  const r = run({ AEM_AUTH: "browser", AEM_INSTANCES: "qa:https://qa.example.com:u:p" });
  assert.equal(r.status, 1);
  assert.match(r.stderr, /AEM_AUTH=browser/);
});

test("undefined ADO variables: no AEM server, no error", () => {
  const r = run({ AEM_INSTANCES: "$(AEM_INSTANCES)", AEM_AUTH: "$(AEM_AUTH)" });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.args, null);
});
