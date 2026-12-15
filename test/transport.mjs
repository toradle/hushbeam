import { strict as assert } from "node:assert";
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import { client } from "../adapters/client.mjs";
import { createServer } from "node:http";
import { createHmac } from "node:crypto";
import { once } from "node:events";
import { writeFileSync } from "node:fs";

const env = (id) => ({
  ...process.env,
  HUSHBEAM_TOKEN_FILE: process.env.HUSHBEAM_HOME + "/" + id + ".token",
});
const session = (id) => client(env(id));
const pi = session("pi");
const omp = session("omp");
const ids = [
  "pi",
  "omp",
  "chatgpt",
  "grokbot",
  "opencode",
  "hermes",
  "antigravity",
  "herdr",
  "claudecode",
];
for (const id of ids) {
  const result = await session(id)({ op: "status" });
  assert.equal(result.id, id);
  assert.equal(result.agents.length, 10);
}
const waiting = pi({ op: "listen" });
const { task } = await pi({ op: "delegate", to: "omp", text: "run tests" });
const {
  events: [assignment],
} = await omp({ op: "inbox" });
assert.equal(assignment.task, task);
await omp({ op: "ack", ids: [assignment.id] });
await omp({ op: "finish", task, status: "completed", text: "passed" });
const wake = await waiting;
assert.equal(wake.events[0].text, "passed");
assert.equal(wake.events[0].task, task);
console.log("Nine identities, live task completion and targeted wake passed");

const bridge = (id, mode, extra = {}, args = []) =>
  spawn(process.execPath, ["adapters/bridge.mjs", mode, ...args], {
    env: { ...env(id), ...extra },
    stdio: ["pipe", "pipe", "inherit"],
  });
const child = bridge("claudecode", "claude-channel");
try {
  const lines = createInterface({ input: child.stdout })[
    Symbol.asyncIterator
  ]();
  const read = async () => JSON.parse((await lines.next()).value);
  const send = (method, id, params = {}) =>
    child.stdin.write(
      JSON.stringify({ jsonrpc: "2.0", method, id, params }) + "\n",
    );
  send("initialize", 1, { protocolVersion: "2025-06-18" });
  assert.ok((await read()).result.capabilities.experimental["claude/channel"]);
  send("notifications/initialized");
  send("tools/list", 2);
  assert.equal((await read()).result.tools[0].name, "hushbeam");
  await omp({ op: "send", to: "claudecode", text: "event" });
  assert.equal((await read()).method, "notifications/claude/channel");
  console.log("MCP stdio and Claude channel frames passed");
} finally {
  child.kill();
}

const messages = [];
const server = createServer(async (req, res) => {
  let body = "";
  for await (const chunk of req) body += chunk;
  messages.push({ url: req.url, body, headers: req.headers });
  res.end("{}");
});
server.listen(0, "127.0.0.1");
await once(server, "listening");
const url = "http://127.0.0.1:" + server.address().port;
const key = process.env.HUSHBEAM_HOME + "/mock.key";
writeFileSync(key, "test");
const hermes = bridge("hermes", "hermes", {
  HERMES_WEBHOOK_URL: url + "/webhooks/test",
  HERMES_SECRET_FILE: key,
});
const oc = bridge("opencode", "opencode", { OPENCODE_URL: url }, ["ses_mock"]);
try {
  for (const to of ["hermes", "opencode"])
    await pi({ op: "send", to, text: "test" });
  for (let i = 0; i < 100 && messages.length < 2; i++)
    await new Promise((r) => setTimeout(r, 50));
  const webhook = messages.find((m) => m.url === "/webhooks/test");
  assert.equal(
    webhook.headers["x-webhook-signature-v2"],
    createHmac("sha256", "test")
      .update(webhook.headers["x-webhook-timestamp"] + "." + webhook.body)
      .digest("hex"),
  );
  assert.ok(messages.find((m) => m.url === "/session/ses_mock/prompt_async"));
  console.log("Hermes signature and OpenCode prompt against local mock passed");
} finally {
  hermes.kill();
  oc.kill();
  server.close();
}
