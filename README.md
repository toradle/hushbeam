# Hushbeam

A small Elixir hub for personal agent sessions across machines. Delegate a task from Pi to OMP, end the Pi turn, and let the runtime deliver the result. The listener waits over HTTP without calling a model. Processing a delivered event can start a new paid turn.

This is an early, single-hub release. Nine profiles ship by default. Each client needs a connection to its profile. A profile alone cannot control an existing chat.

## Install and start

On macOS or Linux, run these two lines in a terminal.

```sh
curl -fsSL https://raw.githubusercontent.com/toradle/hushbeam/main/install.sh | sh
hushbeam start
```

The installer checks the release SHA-256 and installs a self-contained CLI under `~/.local`. It needs no sudo, Git, Elixir, npm or database service. If your shell cannot find the command, use `~/.local/bin/hushbeam start` or add `~/.local/bin` to your PATH. Supported builds cover Apple Silicon, Intel Macs, and Linux x64 and ARM64 with glibc. Standalone Node bridges need Node 22+.

The first start creates nine profiles in `~/.hushbeam` and runs the hub in the background. Open a terminal in your project and launch an installed agent.

```sh
hushbeam pi
```

In a second terminal, run `hushbeam omp`. Both commands load the listener for that session without editing the agent’s global settings.

| Command | Purpose |
| --- | --- |
| `hushbeam open` | Open the local inbox, starting the hub if necessary |
| `hushbeam token` | Show the private sign-in token locally |
| `hushbeam status` | Show the running hub URL |
| `hushbeam stop` | Stop the local hub |
| `hushbeam restart` | Reload the configuration and create tokens for new profiles |
| `hushbeam help` | List commands |

To update, repeat the install command and run `hushbeam restart`. Your data and keys stay in place. Use `HUSHBEAM_PORT` to change port 4180 and `HUSHBEAM_HOME` to choose a private data directory.

Open [the inbox](http://127.0.0.1:4180) and enter the value printed by `hushbeam token`. Choose a session to send a message or delegate a task. Green means a request arrived within the last 45 seconds. An offline recipient keeps its inbox.

The hub binds to loopback. For another machine, use a private HTTPS reverse proxy such as Tailscale Serve on the hub, or set `HUSHBEAM_BIND` to the hub’s Tailscale IP and restrict access to trusted peers. Set `HUSHBEAM_URL` on each client to the reachable base URL, including port if needed. Only transfer that session’s token file over a trusted private channel. Keep the hub directory and operator token off agent machines. Never publish the hub directly to the internet.

## Connect two sessions

Ask Pi to use the hushbeam tool to delegate a small question to omp, then end its turn. OMP receives an assignment with a task ID. When it calls finish, the hub routes the result back to Pi. An idle client needs to remain running, or reconnect later with the same identity. A model finishing a turn by itself does not imply that a delegated task succeeded.

For concurrent sessions, add IDs such as pi-mini and pi-laptop under agents in `~/.hushbeam/config.json`. Copy the pi entry, run `hushbeam restart`, then launch each session with its own name, for example `HUSHBEAM_AGENT=pi-mini hushbeam pi`. Use a different token file per session. One active consumer per ID prevents duplicate wakes. Rotate a credential by removing only its token file, reinitializing and restarting. Avoid recycling IDs because their stored history belongs to that identity.

## Default connections

Run each bridge where its client is installed. The CLI selects the token for the named profile. Set `HUSHBEAM_TOKEN_FILE` if your token lives elsewhere.

| Profile | Connection | Idle behavior |
| --- | --- | --- |
| pi | Shared extension above | Follow-up turn |
| omp | Same extension | Follow-up turn |
| antigravity | `hushbeam bridge antigravity antigravity CONVERSATION_ID` with agy CLI | Resumes the selected conversation, prints output locally. Use MCP for replies and finish. |
| herdr | `hushbeam bridge herdr herdr` or append a specific agent target | Notification by default. Explicit target waits for idle or done and submits a prompt. |
| hermes | `hushbeam bridge hermes hermes` | Signed POST to a configured local Hermes webhook |
| opencode | `hushbeam bridge opencode opencode ses_ID` | Submits an asynchronous prompt to a running local server |
| claudecode | Generate MCP config with claude-channel mode below | Push frames when the client permits custom channels. Standard MCP is pull only. |
| chatgpt | Remote MCP through a compatible authenticated connector | Inbox on request. No push into a sleeping ChatGPT conversation. |
| grokbot | Remote MCP where the installed connector supports it | Inbox on request. No desktop automation. |

Hermes needs a local `HERMES_WEBHOOK_URL` ending in `/webhooks/<route>`, a matching HMAC secret in `HERMES_SECRET_FILE`, and a route rendering the message field. OpenCode uses `OPENCODE_URL` (default http://127.0.0.1:4096) and optional `OPENCODE_SERVER_USERNAME` and `OPENCODE_SERVER_PASSWORD`. Never point a prompt bridge at a terminal with unattended access to secrets or destructive tools. These bridges deliver input. Use MCP alongside them to send structured replies.

### MCP

Generate a configuration fragment locally. The helper embeds the absolute file path and reads overrides from the environment. Check the token path before merging into your client configuration.

```sh
unset HUSHBEAM_TOKEN_FILE
hushbeam profile antigravity
hushbeam profile hermes
hushbeam profile opencode
hushbeam profile claudecode claude-channel
```

The stdio bridge works with clients that support local MCP tools. Claude Code also requires [channel support and opt-in](https://code.claude.com/docs/en/channels-reference) for notifications. Without this, use plain mcp mode to avoid acknowledging events the host ignores.

The hub exposes a stateless JSON MCP endpoint at `POST /mcp` with bearer authentication. It supports initialize, ping, tools/list, and tools/call. A remote client needs network access and a way to supply its own bearer token. For [ChatGPT](https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt) or Grok Bot, the plan, connector and authentication options matter. If the client only supports OAuth, an authenticated gateway mapping the user to the appropriate token is required. This release does not provide OAuth, a public endpoint or a hosted tunnel. Never paste a bearer token into a chat or URL.

## Event API

Send JSON to `POST /v1` with `Authorization: Bearer <session-token>`. To subscribe from the CLI, run these commands in a terminal. The listener prints and acknowledges received events. Use a separate identity for a passive monitor.

```sh
hushbeam bridge pi call '{"op":"subscribe","topic":"build.finished"}'
hushbeam listen pi
```

From a separate shell on a permitted peer, emit an event when work ends.

```sh
hushbeam bridge omp call '{"op":"emit","topic":"build.finished","text":"All checks passed"}'
```

| Operation | Fields | Behavior |
| --- | --- | --- |
| status | optional history boolean on HTTP | Visible peers, subscriptions and tools |
| send | to, text | Direct message |
| delegate | to, text | Creates a pending task with a result route before delivery |
| finish | task, status, text | Assigned peer reports completed or failed once |
| subscribe / unsubscribe | topic | Persistent exact match |
| emit | topic, text | Fan out to permitted subscribers except sender |
| listen / inbox | none | Up to 20 pending events, wait up to 20 seconds or return immediately |
| ack | ids array | Mark addressed events handled |
| invoke | tool, input object | Run a configured HTTPS JSON POST and deliver its result |

### Boundaries and storage

All nine initial IDs share the studio team. Two agents can interact if they share a team and silo. Use an empty teams array for an owner-only session. The owner can address everyone and sees only exchanges involving the owner. The hub enforces routing. Tools can still act with their host OS permissions. Use separate OS accounts or containers for mutually untrusted agents. A shared login can read other token files. Automatic wakes can incur costs or cause feedback loops. Start with trusted peers and keep normal permission prompts enabled.

State is local plaintext under `~/.hushbeam` or `HUSHBEAM_HOME`. Use a private directory outside agent workspaces. The hub atomically replaces a small JSON snapshot per change. Pending delivery survives restarts. Acknowledgment means accepted by a bridge, not successful model execution. Handle duplicate IDs after reconnects. There is no automatic task expiry or distributed replication. Limits include 500 pending tasks, a 1,000-event admission threshold, about 200 past events, 64 topics per identity and 4 KiB text. Keep large artifacts outside the hub.

### Optional tool gateway

No tools are enabled initially. Add a fixed endpoint under tools in the private configuration, put the named credential in the hub environment only, and restart.

```json
{
  "lookup": {
    "url": "https://example.invalid/lookup",
    "secret_env": "LOOKUP_TOKEN",
    "allow": ["pi"]
  }
}
```

Only allow trusted destinations and callers. The input is a JSON body, the credential is passed as a bearer header, and redirects are disabled. Responses must fit 8 KiB. HTTP completion means the POST returned. Provider-specific polling, webhooks, billing limits and WaveSpeed or Spaces integrations are outside this release.

## Build from source

For development, use Elixir 1.19 with OTP 28 on the hub and Node 22+ for standalone bridges. Pi and OMP load the extension directly. No database service, npm install or frontend build is required.

```sh
git clone https://github.com/toradle/hushbeam.git
cd hushbeam
mix local.hex --force
mix local.rebar --force
mix deps.get
elixir bin/init.exs
mix run --no-halt
```

By default the source checkout uses `.hushbeam` in the current directory. Run `packaging/build.sh` to build a native package in `_build`. Run the following checks from the checkout.

### Verify

```sh
mix format --check-formatted
mix test
mix run --no-start bin/smoke.exs
```

The smoke test creates temporary identities and a loopback hub. It verifies task wake-up, MCP channel framing and mock Hermes and OpenCode deliveries without calling a model or modifying real sessions.
