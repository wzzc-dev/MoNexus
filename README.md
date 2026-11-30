# MoNexus V0.1

MoNexus is a local-first desktop workbench for machines, workspaces, Bots,
Chats, tasks and agent sessions. One `monexus` command starts (or reuses) a
`monexus-host` single-instance process and opens the MoUI desktop window on
Linux or macOS. The host keeps the authoritative state — machines,
workspaces/worktrees, Bots/Agents/Chats, agent sessions, decisions,
projects/tasks/runs/evidence, artifacts and the append-only event log — in
SQLite under `~/.monexus`, and serves it over authenticated WebSocket JSON-RPC
on loopback.

Bots own long-lived Agents; a Chat binds one Bot, one Agent and one open
workspace, and its AgentSession streams into the Chat timeline. The same host
can run agent runtimes locally, on a paired runtime machine, or (behind an
explicit gate) over SSH on a remote machine.

V0.1 is the M1–M7 vertical slice plus the P0 Bot/Chat slice (ADR-0017). Its
recovery rule is **silence is not exit**: a Run settles only from an observed
exit code or a verified result. Anything the host cannot observe becomes
`unverifiable` and asks the owner through the Inbox — it is never silently
retried or marked successful. Secrets are redacted before logs, artifacts,
events and audit records.

- Start here: [Quick start](#quick-start), [Acceptance](#acceptance).
- Bot Chats and Agents: [Chat with a Bot](#chat-with-a-bot).
- Remote Agent runtimes: [Install DSH and ACP on a remote machine](#install-dsh-and-acp-on-a-remote-machine).
- Day-to-day use: [`docs/usage.md`](docs/usage.md).
- Failures: [`docs/troubleshooting.md`](docs/troubleshooting.md).
- M7 verification and the architecture §14 mapping: [`docs/m7.md`](docs/m7.md).
- Design: [`docs/architecture.md`](docs/architecture.md), [`docs/adr/`](docs/adr/).
- Desktop visual system: [`docs/design-ui.md`](docs/design-ui.md).

## Install

Two supported ways to get a runnable V0.1: install the packaged tarball, or
build from this worktree.

### Packaged tarball (no MoonBit toolchain needed)

Release artifacts are built per OS/architecture:
`dist/monexus-0.1.0-linux-x86_64.tar.gz` and
`dist/monexus-0.1.0-macos-aarch64.tar.gz` (Apple Silicon), each with a
`.sha256` file. On Linux:

```bash
sha256sum -c monexus-0.1.0-linux-x86_64.tar.gz.sha256
tar -xzf monexus-0.1.0-linux-x86_64.tar.gz
./monexus-0.1.0-linux-x86_64/bin/monexus version
```

On macOS (Apple Silicon):

```bash
shasum -a 256 -c monexus-0.1.0-macos-aarch64.tar.gz.sha256
tar -xzf monexus-0.1.0-macos-aarch64.tar.gz
./monexus-0.1.0-macos-aarch64/bin/monexus version
```

Install layout (the directory name follows `<os>-<arch>`):

```
monexus-0.1.0-<os>-<arch>/
  bin/monexus             launcher (single entry point)
  bin/monexus-host        host executable
  bin/monexus-desktop     native desktop executable
  share/monexus/VERSION
  share/monexus/README.md
  share/monexus/docs/     usage, troubleshooting, architecture, m7, ADRs
  share/monexus/examples/workspace/{README.md,AGENTS.md}
```

Move the directory anywhere (for example `~/opt/monexus-0.1.0`) and add its
`bin/` to `PATH`:

```bash
mv monexus-0.1.0-macos-aarch64 ~/opt/monexus-0.1.0
export PATH="$HOME/opt/monexus-0.1.0/bin:$PATH"
monexus version
```

Keep `bin/` and `share/` together: the launcher resolves its resources
relative to its own path. Add the real `bin/` directory to `PATH` instead of
symlinking a single file elsewhere.

Runtime dependencies are deliberately small. On Linux: glibc, a Vulkan
runtime (`libvulkan.so.1`) and, for a window, Wayland or X11. On macOS the
desktop uses the native AppKit backend; the window needs a logged-in GUI
session (SSH-only sessions should use `--headless`), and no Vulkan, X11 or
Xvfb is involved. `tmux` is optional but required for
durable/crash-recoverable command Runs; `ssh` is only needed for SSH
machines. Node.js is **not** needed to run the packaged binaries.

### From source

Prerequisites:

- MoonBit toolchain with the native target (`~/.moon/bin` on `PATH`).
- **Node.js on `PATH`** — the MoUI skia package runs a node prebuild step.
- Linux: a Vulkan runtime (`libvulkan.so.1`). The desktop package links
  through a repo-local `libvulkan.so` shim, so `libvulkan-dev` is not needed.
  The window also needs Wayland or X11.
- macOS: Xcode command-line tools (for the native build) and a GUI login
  session for the window. SSH-only use `monexus start --headless`.
- Headless verification works without a display on either OS.

```bash
export PATH="$HOME/.moon/bin:$HOME/.nvm/versions/node/v26.13.0/bin:$PATH"
moon build --target native --release $(bash scripts/native_packages.sh)
moon test  --target native $(bash scripts/native_packages.sh)
scripts/package.sh            # tarball + checksum in dist/
```

`scripts/native_packages.sh` prints the workspace packages for the current
host OS. Build/test through it rather than root-wide: a root-wide native build
also compiles the other platform's desktop entry, whose AppKit/Foundation or
Linux-only dependencies cannot be built on this host.

`scripts/package.sh` verifies that the repo `VERSION` file and
`packages/contracts/version.mbt` agree (`0.1.0`), builds
`--target native --release`, and stages the fixed products:

```
_build/native/release/build/monexus/host/host.exe
_build/native/release/build/monexus/desktop/linux_skia/linux_skia.exe   # Linux
_build/native/release/build/monexus/desktop/macos_skia/macos_skia.exe   # macOS
```

It then writes `dist/monexus-<version>-<os>-<arch>.tar.gz` and
`...tar.gz.sha256`. `--skip-build` reuses existing release binaries;
`--out DIR` changes the output root.

From the worktree the launcher picks the release binaries first, then the
debug build, so this also works after a plain `moon build --target native`:

```bash
scripts/monexus.sh version   # or scripts/start.sh
```

## Quick start

```bash
monexus
```

This is `monexus start`: it checks for a live host, reuses it or starts
`monexus-host serve` detached, waits for `host.json`, prints the loopback
endpoint (never the token), then opens the desktop window. The host stays
alive after the window closes (`keepAlive`), so reopening the window is fast
and background Runs keep going. Single-instance protection comes from
`host.status` plus the host's `host.lock` flock.

On Linux without Wayland/X11 the launcher exits with code 3 and a clear
message instead of failing inside the window backend. On macOS, run from a
logged-in GUI session; an SSH-only session should use `--headless`. Use:

```bash
monexus start --headless       # start/reuse the host, print endpoint, no window
monexus status                 # host online/offline, ws_url, token presence
monexus stop                   # stop a host started by this launcher
monexus --help
monexus version
```

Useful variants:

```bash
monexus start --state-dir /tmp/monexus-demo   # isolated state
monexus start --no-keep-alive                 # stop the host when the window exits
MONEXUS_STATE_DIR=/tmp/monexus-demo monexus   # same, via environment
scripts/start.sh                              # equivalent to scripts/monexus.sh start
```

The desktop Settings page shows the connection state, host `ws_url`, token
status (present/missing, never the token), product version, data directory,
host id, launcher hint and last error. It also has Light/Dark appearance and
English/中文 language controls; both choices are saved locally and applied on
the next launch (`MONEXUS_THEME` / `MONEXUS_LANG` cover the first run).

### First run

The host creates `~/.monexus` (mode 0700) before serving:

```
~/.monexus/
  host.json         {ws_url, token, host_id, pid, ...}, mode 0600, atomic rename
  host.lock         single-instance flock
  monexus.db        SQLite + WAL: projections, events, audit
  agents/           per-agent homes
  artifacts/        run/agent artifacts
  logs/             host.log (launcher) and SSH run markers
  examples/hello-workspace/   sample Workspace with README.md, AGENTS.md and a git repo
```

Existing files are never overwritten. The sample workspace is initialized
with `git init` when `git` is available, so Projects/worktrees can be tried
immediately. Restarting the host on the same state dir continues the event
sequence and reconciles projections from the append-only log.

## Register machines

The desktop **Manage → Machines** page can add/probe/remove machines. The CLI
uses the same RPC surface through `monexus host` (the host must be running):

```bash
# This machine: a host-side local provider, no SSH.
monexus host machine add --kind local --name "this machine"

# An SSH machine. Use explicit values for predictable unattended behavior.
monexus host machine add --name box --host 10.0.0.5 --port 22 --user me \
  --identity ~/.ssh/id_ed25519 --use-ssh-config false \
  --host-key-policy accept-new --known-hosts-file ~/.monexus/known_hosts

monexus host machine list
monexus host machine probe --id mch_... --timeout-seconds 10
monexus host machine remove --id mch_...
```

`--kind local` is an additive V0.1 contract extension: the record stores
`kind=local`, uses the local workspace provider, and gets a local capability
profile (OS, arch, shell, display, parallel limit) without running `ssh`.
The default kind remains `ssh`, so existing SSH records are unchanged.
`--use-ssh-config true` inherits `~/.ssh/config` and records the effective
`ssh -G` values; explicit flags are the source of truth when it is false.
Probe failures are classified as `Unauthorized`, `Timeout`, `NotFound`,
`Unreachable`, `HostKeyRejected` or `RemoteError` with a readable reason.

## Open a Workspace

In the desktop: **Manage → Projects** → pick a machine (the local record or an
SSH one), enter a root path, **Open project**. The page lists the directory,
reads/writes files atomically via temp-file + rename, shows git status/diff,
opens a terminal, and creates worktrees.

From the CLI:

```bash
monexus host rpc --method workspace.open \
  --params '{"target":"mch_...","root":"/home/me/project"}'

monexus host rpc --method worktree.create \
  --params '{"workspace_id":"wsp_...","branch":"m7-demo","path":"/tmp/wt-demo","base":""}'

monexus host rpc --method worktree.list --params '{"workspace_id":"wsp_..."}'
```

`target` accepts a machine id; `"local"` or an empty target uses the local
provider. The first-run sample is
`~/.monexus/examples/hello-workspace`; open it with the local machine.

## Start an Agent session

Desktop: **Manage → Bots** → open a Bot → **Agents** to create or select an
Agent, then open **Chats** and send a message (or press **Start session** in
the composer). The streamed transcript, state, follow-up prompts and stop
controls live in the Chat. ACP permission requests are converted into
Decisions and appear in the Inbox; nothing is auto-approved.

Agents belong to a Bot and move through `provisioning`, `active`, `suspended`,
`retired` and `deleted`. A retired Agent stays listed so the owner can delete
it once its sessions are terminal; deletion appends an audit tombstone and
removes the Agent from new Chats while historical sessions keep resolving it.

### Chat with a Bot

Desktop: **Manage → Bots** → create a Bot and an Agent for it, then
**Chats** → **New Chat**, choose the Bot, Agent and an open workspace, and
send the first message. The first send starts the AgentSession and queues the
prompt, so a Chat needs no separate start step; the composer's Agent selector
chooses the Agent for the next session after the current one ends.

Chat messages and session boundaries are the durable history authority. The
runtime transcript is an execution/audit cache, not UI replay: after a host
restart the Chat shows its messages and the next turn starts a new runtime
transcript. A Chat on an SSH workspace needs remote Agent execution enabled
first; see
[Install DSH and ACP on a remote machine](#install-dsh-and-acp-on-a-remote-machine).

CLI example with the test double (no account or network needed):

```bash
monexus host rpc --method agent.probe --params '{
  "agent_id":"mock","mode":"acp","command":"node",
  "args":["tests/agent/mock_acp_agent.mjs"],"env":{}}'

monexus host rpc --method agent.start --params '{
  "agent_id":"mock","mode":"acp","command":"node",
  "args":["tests/agent/mock_acp_agent.mjs"],
  "workspace_id":"wsp_...","prompt":"hello"}'

monexus host rpc --method agent.read --params '{"session_id":"ags_...","cursor":0}'
monexus host rpc --method agent.stop --params '{"session_id":"ags_..."}'
```

A real ACP session needs Node on the host, network access for the first
`npx -y @agentclientprotocol/claude-agent-acp@0.113.0` download, and a
logged-in Claude Code account on the host machine. The host spawns the adapter
with `env -u CLAUDECODE` and reuses the machine's login; it never reads or
logs credentials. Without a login the readiness probe fails and the Inbox
shows a readiness Decision. The real adapter was verified on 2026-11-30
(`@agentclientprotocol/claude-agent-acp 0.113.0`): the readiness probe passed
and one real turn streamed the requested output with
`stop_reason=end_turn`.

A DSH Agent uses software `dsh`: blank command/args default to
`dsh --profile acp`, and the ACP profile needs its own working model route and
credentials (see [`docs/usage.md`](docs/usage.md) §4). If the host cannot
resolve `dsh` on its PATH, create the Agent with an absolute node command and
the DSH `lib/bin.js` path — the same rule documented for remote launch below.

Agent sessions run locally by default; a paired runtime machine is selected
with `machine_id`. SSH-backed agent sessions are a gated PoC
(`MONEXUS_AGENT_SSH=1`) and need the runtime installed on the remote account —
see
[Install DSH and ACP on a remote machine](#install-dsh-and-acp-on-a-remote-machine).
Without the gate an SSH workspace returns the local-only error. For the PoC, a
turn that loses its transport ends as `lost` (stop reason `lost`, event
`agent.session.lost`) and a remote agent that exits mid-turn ends as
`interrupted` (stop reason `interrupted`, event `agent.session.interrupted`);
neither is a success, and a clean turn followed by EOF is still `exited`.

## Install DSH and ACP on a remote machine

An SSH workspace can host a MoNexus Agent only when the remote account has an
agent runtime installed, a working model route, and the host is started with
`MONEXUS_AGENT_SSH=1`. The examples below use `me@10.0.0.10` and
`/home/me/.nvm/versions/node/v26.13.0`; replace them with your machine and
Node prefix. They install DSH (whose `acp` profile speaks ACP over stdio) and
the Claude ACP adapter, so either kind of Agent can run remotely.

### Automated setup

`scripts/remote_agent_setup.sh` performs the steps below over SSH and prints
the values for step 6. It assumes key-based SSH auth to the same account and
identity MoNexus uses, and it never reads the local credential store or prints
the key:

```bash
# Install/upgrade the pinned versions and point the acp profile at a custom
# OpenAI-compatible provider.
scripts/remote_agent_setup.sh --install --configure \
  --provider acme-gateway \
  --base-url https://gateway.example.com/v1 \
  --model acme-chat \
  --api-key-env ACME_API_KEY \
  --reasoning-effort max \
  me@10.0.0.10

# Store the route key from stdin. The default run above already verified both
# ACP handshakes; --no-probe skips that check.
printf '%s\n' "$ACME_API_KEY" | \
  scripts/remote_agent_setup.sh --store-key --api-key-env ACME_API_KEY \
  me@10.0.0.10
```

The script writes `~/.dsh/profiles/acp/cordis.patch.yml` with a timestamped
backup (a non-empty patch is replaced only with `--force`) and the `refs` entry
in `~/.dsh/.credentials.yaml` with mode 600. It does not create the MoNexus
machine, workspace, Agent or Chat, and it does not restart the host. Use
`--deepseek-compat` when the gateway needs the DeepSeek-style request switches.
Run `scripts/remote_agent_setup.sh --help` for every option and for the
`--port`, `--identity` and `--node-prefix` variants.

### 1. Check the remote runtime

Node.js 20 or newer and npm must be available to the remote account. A plain
`ssh host command` runs with a minimal PATH, so check through a login shell:

```bash
ssh -t me@10.0.0.10 'bash -lc "node -v && npm -v"'
```

The examples below assume npm global installs under the account's nvm prefix,
for example `~/.nvm/versions/node/v26.13.0`. If `node` is not on the login
PATH, install it first (nvm, distro package or a `~/.local/bin` symlink).

### 2. Install DSH and the ACP adapter

```bash
ssh me@10.0.0.10
export PATH="$HOME/.local/bin:$PATH"
npm install -g --no-audit --no-fund \
  --allow-scripts=@deepseek-ai/dsh-subprocess-local,koffi,node-pty,protobufjs \
  @deepseek-ai/dsh@0.2.2-rc.5 \
  @agentclientprotocol/claude-agent-acp@0.113.0
```

`--allow-scripts` is required by npm 11 and newer, which block lifecycle
scripts by default; the four named packages need their install hooks. Omit
the flag on older npm. Use the version pair above unless you are deliberately
testing another one.

### 3. Resolve the absolute paths

`ssh -T` starts the Agent through a fixed `sh -c` script with the remote
account's reduced PATH, so a bare `dsh` will normally not resolve. Record the
absolute node and JavaScript entry points to put into the MoNexus Agent:

```bash
NODE="$(readlink -f "$(command -v node)")"
DSH_JS="$(npm root -g)/@deepseek-ai/dsh/lib/bin.js"
ACP_JS="$(npm root -g)/@agentclientprotocol/claude-agent-acp/dist/index.js"
printf 'command: %s\nDSH args: %s --profile acp\nACP args: %s\n' \
  "$NODE" "$DSH_JS" "$ACP_JS"
```

For the example prefix the result is:

```
command: /home/me/.nvm/versions/node/v26.13.0/bin/node
DSH args: /home/me/.nvm/versions/node/v26.13.0/lib/node_modules/@deepseek-ai/dsh/lib/bin.js --profile acp
ACP args: /home/me/.nvm/versions/node/v26.13.0/lib/node_modules/@agentclientprotocol/claude-agent-acp/dist/index.js
```

If your remote account uses a different prefix, use the paths it prints — do
not copy the example verbatim.

### 4. Verify ACP initialize

```bash
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":1}}' \
  | "$NODE" "$DSH_JS" --profile acp
```

The first stdout line must be an ACP response with
`"protocolVersion":1` and `agentInfo.name` `deepseek-harness-acp`. Repeat with
`"$NODE" "$ACP_JS"` for the Claude adapter; it reports
`agentInfo.name` `@agentclientprotocol/claude-agent-acp`. Diagnostics go to
stderr; ACP stdout must stay JSON-RPC only. Check the remote install with
`--version` too (`0.2.2-rc.5` and `0.113.0` in the example).

### 5. Configure model credentials on the remote account

MoNexus never copies model keys or private keys to the remote machine; the
remote account authenticates itself:

- DSH: configure a model route and its key for the `acp` profile. The shipped
  route is `deepseek-official`, which needs `DEEPSEEK_API_KEY` stored through
  DSH's credentials service (its web Models page writes it) or present in the
  launching environment. A plain `ssh -T` session does not read `.bashrc`, so
  exporting the key in an interactive shell is not enough; use the credentials
  service, or override `~/.dsh/profiles/acp/cordis.patch.yml` to a route whose
  key is already stored on the remote account. Without a key, `session/prompt`
  fails with `no API key for provider route "deepseek-official"` even though
  `initialize` and `session/new` succeed.
- Claude: run `claude` once on the remote account and complete login.

Do not copy `~/.ssh`, `~/.dsh/.credentials.yaml` or other secrets into the
MoNexus state directory. The host only stores the machine's SSH identity
reference and never logs credentials.

#### Custom OpenAI-compatible provider

The shipped `deepseek-official` route is not the only option: the `acp` profile
already mounts `@deepseek-ai/dsh-llm-pi-ai`, so `cordis.patch.yml` can declare
any OpenAI-compatible endpoint. This patch registers an `acme-gateway` route,
selects it for both the default model and the ACP app, and keeps the key out of
the file by naming a credential reference:

```yaml
- id: agent-default-model
  name: '@deepseek-ai/dsh-agent-default-model'
  config:
    provider: acme-gateway
    model: acme-chat
- id: llm-pi-ai
  name: '@deepseek-ai/dsh-llm-pi-ai'
  config:
    providers:
      acme-gateway:
        apiKeyEnv: ACME_API_KEY
        api: openai-completions
        baseURL: https://gateway.example.com/v1
        models:
          - id: acme-chat
            name: acme-chat
- id: acp
  name: '@deepseek-ai/dsh-acp'
  config:
    provider: acme-gateway
    model: acme-chat
```

Store `ACME_API_KEY` through DSH's Models page or as a `refs` entry in
`~/.dsh/.credentials.yaml` (mode 600), exactly like the shipped route:

```yaml
version: 1
refs:
  ACME_API_KEY: <key>
```

`apiKeyEnv` is a credential reference resolved per request; omitting it keeps
the route keyless. A model can declare `reasoningEfforts` and the two profile
entries can set `reasoningEffort`; `compat` switches such as
`supportsDeveloperRole` and `maxTokensField` reshape requests for gateways that
need them. Changes take effect on the next request, so no DSH restart is
required. The setup script writes this patch with `--configure` and stores the
key with `--store-key`; see [Automated setup](#automated-setup).

### 6. Create a remote Agent with absolute command/args

Register the machine with example values:

```bash
monexus host machine add --name box --host 10.0.0.10 --port 22 --user me \
  --identity ~/.ssh/id_ed25519 --use-ssh-config false \
  --host-key-policy accept-new --known-hosts-file ~/.monexus/known_hosts
monexus host machine probe --id mch_... --timeout-seconds 10
```

In **Manage → Bots** → **Agents**, create an Agent with launch kind **ACP**
whose software is `dsh` (or Claude), and enter the absolute paths from step 3
(or the `command`/`args` values the setup script printed):

| Field | DSH | Claude |
| --- | --- | --- |
| command | `/home/me/.nvm/versions/node/v26.13.0/bin/node` | same node path |
| args | `/home/me/.nvm/versions/node/v26.13.0/lib/node_modules/@deepseek-ai/dsh/lib/bin.js --profile acp` | `/home/me/.nvm/versions/node/v26.13.0/lib/node_modules/@agentclientprotocol/claude-agent-acp/dist/index.js` |

Separate the arguments with spaces in the desktop form; these paths contain no
spaces. A bare `dsh` also fails when the remote PATH lacks its bin directory
(usually `~/.nvm/.../bin` or `~/.local/bin`); the absolute form is the reliable
choice for `ssh -T`. The runtime binding is fixed when an Agent is created, so
create a new Agent for the remote machine instead of reusing one that was
created with a bare command.

Then open a workspace on that machine in **Manage → Projects**, create a Chat
with the remote workspace and the Agent, and send a message. The first send
starts the session and queues the prompt.

### 7. Start the host with remote Agent execution enabled

Stop any host that is already running first: `monexus start` reuses a live
host and cannot change its environment (`monexus stop`, or stop the
`monexus-host serve` process directly).

```bash
monexus stop
MONEXUS_AGENT_SSH=1 monexus start
# or, managing the host directly:
MONEXUS_AGENT_SSH=1 monexus-host serve --state-dir ~/.monexus
```

The gate is off by default. Without it, `chat.agent_session.start` returns
`agent sessions currently run only on local workspaces`, and the Chat shows
that the remote runtime is not enabled; with it, the host launches the adapter
through `ssh -T`, using the machine's stored identity, known-hosts file and
host-key policy. Remote sessions keep the same failure semantics: losing the
transport ends `lost`/`interrupted`, never a silent success. The host does not
auto-install anything on the remote machine; repeat the steps above after
replacing the remote OS or Node prefix.

## Tasks, evidence and approvals

Desktop: **Tasks** → choose the open Project, create a task with a title and
one `verify` command per line, then dispatch a command Run to a machine.
Evidence must pass before a Run becomes `succeeded`; a failed verify parks
the Run in `waiting_approval` and creates a Decision.

CLI sketch:

```bash
monexus host rpc --method project.create --params '{
  "name":"demo","verify":["sh -c \"test -f verify.txt\"","echo verify-ok"]}'

monexus host rpc --method task.create --params '{
  "title":"parallel local+ssh","project_id":"prj_...","workspace_id":"wsp_..."}'

monexus host rpc --method run.create --params '{
  "task_id":"tsk_...","workspace_id":"wsp_...","machine_id":"mch_...",
  "mode":"command","command":"sh -c \"sleep 2; echo done\"",
  "idempotency_key":"demo/1"}'

monexus host rpc --method decision.list --params '{"status":"pending"}'
monexus host rpc --method decision.respond \
  --params '{"decision_id":"dec_...","option_id":"waive","text":"accepted"}'
```

Two Runs of one task may target different machines/workspaces and execute in
parallel up to each machine's `max_parallel` (`MONEXUS_MAX_PARALLEL`, default
4). A finished task rolls up as, for example, `2/2 runs succeeded`. Verify
failure offers three Inbox answers:

- `waive` — stamp the failed evidence as waived, then succeed;
- `retry` — re-run the verify gate and ask again if it fails;
- `fail` — settle the Run as failed.

Command risk policy also runs before a Run exists. Read-only commands are
allowed; destructive/high-risk commands such as `rm -rf build` become an
approval Decision; root/system commands such as `sudo ...`, `mkfs`,
`shutdown` or `systemctl` are denied and audited.

## Failure recovery

The three V0.1 recovery scenarios settle through the same policy:

1. **Desktop exits / reconnects.** The host keeps running (`keepAlive`).
   Reopening the window reconnects to the same `host.json`, replays state and
   resumes the Inbox. Link transitions are visible on Settings; set
   `MONEXUS_LINK_TRACE=1` to trace `link connecting/online/offline` on stdout.
2. **Host restarts.** On startup the host reconciles projections and every
   active Run. A durable tmux session is polled: an observed exit 0 continues
   to the evidence gate (`run.reconcile.reconnect`), a non-zero exit fails,
   a dead/missing pane becomes `lost`, and an unobservable transport becomes
   `unverifiable` — never a silent success. `lost` retries once automatically;
   `unverifiable` never auto-retries and immediately raises a recovery
   Decision.
3. **SSH disconnect / unreachable machine.** A short drop is tolerated.
   Persistent transport failure marks the Run `lost`/`unverifiable` with an
   explanation, tears down the durable session and raises a recovery Decision
   (Retry / Fail / Waive) for the owner.

Run **Inbox** is the single attention queue: **Needs you**, **waiting**
(answered but work continues) and **handled**. Recovery Decisions show the
Run status and stop reason. `monexus host rpc --method audit.list --params
'{"limit":100}'` exposes policy verdicts, Decision answers and recovery
actions; secrets and bearer tokens are absent from events, logs, artifacts
and audit detail.

## Acceptance

`scripts/acceptance.sh` runs V0.1 end to end under a throwaway `HOME`:

```bash
scripts/acceptance.sh
# or reuse repository binaries without packaging:
ACCEPTANCE_SKIP_PACKAGE=1 scripts/acceptance.sh
# also probe a real, logged-in ACP adapter once:
M7_REAL_ACP=1 scripts/acceptance.sh
```

It builds packages the tarball, verifies its SHA-256, unpacks it, and drives
the **installed** `bin/monexus` / `monexus-host` / `monexus-desktop` against
`<temp>/.monexus`. External dependencies are substituted, not contacted:

- SSH machines use a throwaway **loopback sshd** (random 127.0.0.1 port,
  temporary host/client keys, temporary known-hosts file; the real `~/.ssh`
  is asserted untouched);
- the unreachable-SSH scenario uses a fake `ssh` on `PATH` with an injectable
  disconnect mode;
- the desktop reconnect scenario runs the real window under `xvfb-run` when
  no physical display exists.

Those substitutes are the script's, not the whole V0.1 record. On 2026-11-25
a real **Debian 13 x86_64** machine was verified separately: `machine
add`/probe online with a Linux x86_64 profile, remote workspace
read/write/git/terminal, and parallel local + remote Runs `2/2 runs
succeeded` with all evidence verified. **Ubuntu has not been separately
verified; do not read the Debian result as Ubuntu.** RISC-V is out of V0.1
scope.

macOS support was verified separately on 2026-11-27 on **macOS aarch64**
(Apple Silicon): `moon build --target native` (debug and release; both the
Linux and macOS desktop entries), `moon test --target native` 524/524,
`scripts/package.sh` (13 MB tarball + SHA-256), `scripts/host_smoke.sh`, and
the installed launcher's `start --headless` / `status` / `stop` lifecycle. The
installed `monexus-desktop` was also launched from a GUI login session: the
process stayed alive and traced `link online` to the headless host (the
window's interactive controls were not driven automatically).
`scripts/acceptance.sh` still relies on a loopback sshd and `xvfb-run`, so its
in-script run remains Linux-only; macOS packaging is covered by
`scripts/package.sh` and the macOS CI job.

The script prints one `PASS`/`FAIL`/`SKIP` row per requirement (packaging plus
items a–h) and a `SUMMARY checks=... failed=... result=...` line; it exits
non-zero on any failure. The verified run and the per-item architecture §14
mapping are in [`docs/m7.md`](docs/m7.md). The M1–M6 regression smokes remain
available:

```bash
scripts/host_smoke.sh       # M1 host
scripts/machine_smoke.sh    # M2 machines, temp sshd
scripts/workspace_smoke.sh  # M3 workspace/worktree/lease/terminal, native harness + temp sshd
scripts/agent_smoke.sh      # M4 ACP session/permission/memory, mock adapter
scripts/agent_ssh_smoke.sh  # PoC: mock ACP over ssh -T, temp sshd + temp keys
scripts/task_smoke.sh       # M5 tasks/runs/evidence/search, temp sshd
scripts/recovery_smoke.sh   # M6 recovery matrix, fake ssh faults
```

## CI

`.github/workflows/ci.yml` (workflow **CI**) runs on pull requests, pushes to
`main` and manual dispatch. On `ubuntu-latest`, **`build-test-acceptance`**
(timeout 60 minutes) runs the platform-scoped `moon build`/`moon test` via
`scripts/native_packages.sh`, the loopback-sshd smokes (`machine`,
`workspace`, `task`, `agent_ssh`), the headless `agent_smoke.sh`, and
`scripts/acceptance.sh` — all under throwaway `HOME`/state dirs, with no real
remote or credential. On `macos-15` (Apple Silicon), **`build-test-macos`**
runs the same platform-scoped build/test, `scripts/package.sh`,
`scripts/host_smoke.sh` and the installed launcher's headless
start/status/stop check. Require both checks for merges to `main`.

## Layout

```
moon.work                     workspace manifest
VERSION                       product version (0.1.0)
packages/contracts/           JSON-RPC, discovery, machine/agent/bot/chat/task/version contracts
packages/machines/            SQLite store + projections/replay
packages/bots/                Bot/Agent/Chat invariants and event-sourced state
packages/providers/           SSH/PTY, local-or-SSH workspace, ACP agent, policy
packages/host-client/         host.json discovery + WebSocket JSON-RPC client
services/host/                monexus-host executable + handlers + recovery
apps/desktop/app/             MoUI model/update/view, host-link/workers, tests
apps/desktop/linux_skia/      Linux native entry + Vulkan linker shim
apps/desktop/macos_skia/      macOS native entry (AppKit backend)
scripts/monexus.sh, start.sh  single-command launcher
scripts/package.sh            release build, install layout, tar.gz + SHA-256
scripts/remote_agent_setup.sh remote DSH/ACP install, provider patch, credential
scripts/acceptance.sh         fresh-HOME PASS/FAIL acceptance
tests/agent/                  mock ACP/stdout test doubles (test-only, JS)
docs/m1.md … docs/m7.md       milestone notes, verification and limitations
docs/usage.md, troubleshooting.md
docs/adr/                     architecture decisions
spikes/m0/                    frozen M0 spike
```

## Protocol and data

- Transport: WebSocket JSON-RPC 2.0 at `ws://127.0.0.1:<random>/ws`;
  `Authorization: Bearer <token>` during upgrade (missing/wrong token → 401).
- Requests include `host.status`, `events.subscribe/list`, `machine.*`,
  `workspace.*`, `worktree.*`, `lease.*`, `terminal.*`, `agent.*`, `bot.*`,
  `chat.*` (including `chat.agent_session.start/end`, `chat.send` and
  `chat.read`), `decision.*`, `project.*`, `task.*`, `run.*`, `artifact.read`,
  `search.sessions`, `audit.list`, and the generic `rpc --method ...`.
  Every request carries a non-empty `params.client_request_id`; the host
  caches responses for retries with the same key.
- Notifications: `events.event` (full projection in the ADR-0002 envelope),
  plus a `host.heartbeat` every second (`--heartbeat-ms`). Machine, workspace,
  agent, Bot/Chat/AgentSession, decision, task/run/evidence, artifact and audit
  events each carry enough state for the desktop to upsert without another
  request.
- Persistence: SQLite WAL at `<state_dir>/monexus.db`, with monotonic
  `meta.last_seq`; startup replays the machine/workspace/Bot-Chat/task
  projections and reconciles agent sessions and active Runs. The in-memory
  event ring feeds `events.subscribe --since`; older history is available
  through `events.list --since`.
- Errors: JSON-RPC `-32700/-32600/-32601/-32602/-32603`; provider kinds
  `unauthorized|timeout|not_found|unreachable|host_key|remote|invalid|
  conflict|internal` (plus `readiness|unsupported` for agents), with a
  readable message prefix.

## Known limitations (V0.1)

- Packaging is verified for Linux x86_64 and macOS aarch64. The launcher is a
  POSIX shell script; there is no Windows build, installer, auto-update or
  code signing. macOS x86_64 is buildable by the same scripts but was not
  separately exercised.
- Remote machine verification covers a real **Debian 13 x86_64** machine
  (machine add/probe online, remote workspace read/write/git/terminal,
  parallel local + remote Runs `2/2` with evidence verified). Ubuntu 24.04
  x86_64 was used for the remote DSH/Claude ACP install and `initialize` /
  `session/new` handshake (2026-11-30), but not the full M7 matrix — Debian is
  not Ubuntu, and RISC-V is out of V0.1 scope.
- The Linux window needs Wayland/X11; headless Linux machines use `--headless`,
  tests, or `xvfb-run` (there is no built-in virtual display). The macOS
  window needs a logged-in GUI session; use `--headless` over SSH.
- Building from source needs MoonBit + Node; the packaged binaries do not
  need Node at runtime.
- A real ACP session needs Node on the target, a first-run npx download of
  `@agentclientprotocol/claude-agent-acp@0.113.0` and a logged-in account. The
  adapter was verified locally on 2026-11-30 (readiness plus one turn,
  `stop_reason=end_turn`). Agent runtime transcripts are not replayed after a
  host restart; the visible Chat timeline, session records, decisions and
  artifacts are durable.
- SSH-backed agent sessions remain a gated PoC (`MONEXUS_AGENT_SSH=1`,
  [ADR-0011](docs/adr/0011-agent-over-ssh.md)). The remote account needs Node,
  DSH or the Claude ACP adapter, a working model route, and an Agent bound to
  absolute command/args because `ssh -T` uses a reduced PATH. There is no
  host-driven install, reconnect or transcript resume; the operator-run
  `scripts/remote_agent_setup.sh` sets up the runtime explicitly. Losing the
  transport settles `lost`/`interrupted`, never a silent success. See
  [Install DSH and ACP on a remote machine](#install-dsh-and-acp-on-a-remote-machine).
- Durable command Runs need `tmux` on the target. Without it the host uses a
  synchronous fallback and such a Run is `unverifiable` after a host restart.
- Probing is manual (**Manage → Machines** or CLI); there is no background
  probe loop. Heartbeats are host events, not per-machine liveness checks.
- File listing is one directory level; reads are whole-file and diffs stop at
  128 KiB. No recursive walk or file watcher.
- The response idempotency cache is in memory; a retry with the same
  `client_request_id` after a host restart may execute again. The desktop uses
  fresh ids per command.
- One request in flight per connection; the desktop uses a separate command
  connection for machine RPCs.
- `HostStatus.pid` / `HostInfo.pid` are `0` because the pinned MoonBit runtime
  exposes no portable `getpid`.
- On SIGINT/SIGTERM a stale `host.json` is tolerated and overwritten on the
  next start; the OS releases the flock.
- Verify commands run serially per Run; a waiver applies to every failed
  evidence row of that Run. Search may report the `like` backend instead of
  FTS5 depending on the bundled SQLite.
- `events.subscribe --since` replays only from the 256-event in-memory ring
  (seeded from SQLite at startup); use `events.list --since` for older
  history.
- OpenSSH resolves `~` in `ssh -G` using the passwd home, not `$HOME`; pass
  explicit identity/known-hosts paths when state must be isolated.
- Owner-declared command text is stored verbatim (it is the program and the
  retry source), so credentials must come from the machine account. Agent env
  names that look secret are redacted.
- A recovered Run without a persisted `worktree_id` verifies in the workspace
  root; a worktree created but not attached before a crash is an accepted
  edge case.
- tmux session names use the last 12 characters of the Run id; two live hosts
  sharing one tmux server can collide.
- No web/wasm desktop target yet.

## Licenses

MoNexus code is Apache-2.0. MoUI (`wzzc-dev/moui`) and
`wzzc-dev/moui_skia_renderer` are Apache-2.0 dependencies fetched at build
time; they are **not** vendored. SQLite is used through
`moonbit-community/sqlite3` (bundling SQLite 3.49.1, public domain) and is
likewise fetched, not vendored.
