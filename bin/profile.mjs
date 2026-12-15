// Run on the client machine. Output never contains a token value.
import { fileURLToPath } from "node:url";
import { resolve } from "node:path";
const [id, mode = "mcp"] = process.argv.slice(2);
if (
  !/^[a-z][a-z0-9_-]{0,47}$/.test(id || "") ||
  id === "owner" ||
  !["mcp", "claude-channel"].includes(mode)
)
  throw Error("Use node bin/profile.mjs AGENT_ID [mcp|claude-channel]");
const command = process.execPath;
const args = [
  fileURLToPath(new URL("../adapters/bridge.mjs", import.meta.url)),
  mode,
];
const env = {
  HUSHBEAM_URL: process.env.HUSHBEAM_URL || "http://127.0.0.1:4180",
  HUSHBEAM_TOKEN_FILE: resolve(
    process.env.HUSHBEAM_TOKEN_FILE || ".hushbeam/" + id + ".token",
  ),
};
const config =
  id === "opencode"
    ? {
        mcp: {
          hushbeam: {
            type: "local",
            command: [command, ...args],
            environment: env,
          },
        },
      }
    : id === "hermes"
      ? { mcp_servers: { hushbeam: { command, args, env } } }
      : { mcpServers: { hushbeam: { command, args, env } } };
console.log(JSON.stringify(config, null, 2));
