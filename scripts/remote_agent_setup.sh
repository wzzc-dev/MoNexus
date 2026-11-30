#!/usr/bin/env bash
# Prepare an SSH machine for MoNexus Agent sessions over ACP.
#
# It installs DSH and the Claude ACP adapter (--install), points the DSH `acp`
# profile at a custom OpenAI-compatible provider (--configure), stores that
# provider's key (--store-key), verifies the adapter handshakes, and prints the
# absolute command/args for the MoNexus Agent form. It never prints, logs or
# commits the key, and it never reads the local DSH credential store.
#
# Prerequisites: key-based SSH auth to the same account and identity MoNexus
# uses, Node.js 20+ and npm on the remote login shell. The script does not
# create the MoNexus machine, workspace, Agent or Chat, and does not restart
# the host.
#
# Usage:
#   scripts/remote_agent_setup.sh me@10.0.0.10
#   scripts/remote_agent_setup.sh --install me@10.0.0.10
#   scripts/remote_agent_setup.sh --install --configure \
#     --provider acme-gateway --base-url https://gateway.example.com/v1 \
#     --model acme-chat --api-key-env ACME_API_KEY me@10.0.0.10
#   printf '%s\n' "$ACME_API_KEY" | scripts/remote_agent_setup.sh --store-key \
#     --api-key-env ACME_API_KEY me@10.0.0.10
set -euo pipefail

HOST=""
PORT="22"
IDENTITY=""
NODE_PREFIX=""
DO_INSTALL="0"
DO_CONFIGURE="0"
DO_STORE_KEY="0"
FORCE="0"
PROBE="1"
PROVIDER=""
API="openai-completions"
BASE_URL=""
MODEL=""
REASONING_EFFORT=""
DEEPSEEK_COMPAT="0"
API_KEY_ENV="MONEXUS_DSH_API_KEY"

DSH_VERSION="0.2.2-rc.5"
CLAUDE_ACP_VERSION="0.113.0"

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

note() {
  printf 'note: %s\n' "$*" >&2
}

usage() {
  cat <<'EOS'
Usage: scripts/remote_agent_setup.sh [options] <user@host>

Install and configure a remote ACP agent runtime for MoNexus.

Options:
  --port N                 SSH port (default 22)
  --identity FILE          SSH private key (default: ssh-agent/config)
  --node-prefix DIR        Node prefix to put on the remote login PATH,
                           for example ~/.nvm/versions/node/v26.13.0
  --install                Install/upgrade DSH and the Claude ACP adapter
  --configure              Write a custom provider into the acp profile patch
  --provider ID            Provider route id (lowercase, hyphenated)
  --api NAME               Wire protocol (default openai-completions)
  --base-url URL           Provider base URL, e.g. https://gateway.example.com/v1
  --model ID               Model id served by the route
  --reasoning-effort LVL   off|low|medium|high|xhigh|max (optional)
  --deepseek-compat        Add the DeepSeek-style compat switches
  --api-key-env NAME       Credential reference (default MONEXUS_DSH_API_KEY)
  --store-key              Read one key line from stdin and store it remotely
  --force                  Replace a non-empty acp profile patch
  --no-probe               Skip the ACP initialize handshakes
  -h, --help               Show this help

--configure requires --provider, --base-url and --model. --store-key reads
stdin, so pipe the key in; it is never echoed, logged or put in argv. The
script writes:
  ~/.dsh/profiles/acp/cordis.patch.yml   (with a timestamped backup)
  ~/.dsh/.credentials.yaml               (mode 600, refs section)
It does not create the MoNexus machine/Agent/Chat or restart the host.
EOS
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --port)
      [ "$#" -ge 2 ] || die "--port needs a value"
      PORT="$2"
      shift 2
      ;;
    --identity)
      [ "$#" -ge 2 ] || die "--identity needs a value"
      IDENTITY="$2"
      shift 2
      ;;
    --node-prefix)
      [ "$#" -ge 2 ] || die "--node-prefix needs a value"
      NODE_PREFIX="$2"
      shift 2
      ;;
    --install)
      DO_INSTALL="1"
      shift
      ;;
    --configure)
      DO_CONFIGURE="1"
      shift
      ;;
    --provider)
      [ "$#" -ge 2 ] || die "--provider needs a value"
      PROVIDER="$2"
      shift 2
      ;;
    --api)
      [ "$#" -ge 2 ] || die "--api needs a value"
      API="$2"
      shift 2
      ;;
    --base-url)
      [ "$#" -ge 2 ] || die "--base-url needs a value"
      BASE_URL="$2"
      shift 2
      ;;
    --model)
      [ "$#" -ge 2 ] || die "--model needs a value"
      MODEL="$2"
      shift 2
      ;;
    --reasoning-effort)
      [ "$#" -ge 2 ] || die "--reasoning-effort needs a value"
      REASONING_EFFORT="$2"
      shift 2
      ;;
    --deepseek-compat)
      DEEPSEEK_COMPAT="1"
      shift
      ;;
    --api-key-env)
      [ "$#" -ge 2 ] || die "--api-key-env needs a value"
      API_KEY_ENV="$2"
      shift 2
      ;;
    --store-key)
      DO_STORE_KEY="1"
      shift
      ;;
    --force)
      FORCE="1"
      shift
      ;;
    --no-probe)
      PROBE="0"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      die "unknown option: $1 (see --help)"
      ;;
    *)
      [ -z "$HOST" ] || die "unexpected extra argument: $1"
      HOST="$1"
      shift
      ;;
  esac
done

if [ "$#" -gt 0 ]; then
  [ -z "$HOST" ] || die "unexpected extra argument: $1"
  HOST="$1"
  shift
fi
[ "$#" -eq 0 ] || die "unexpected extra argument: $1"
[ -n "$HOST" ] || die "missing <user@host> (see --help)"

case "$PORT" in
  ''|*[!0-9]*) die "--port must be a number" ;;
esac

if [ "$DO_CONFIGURE" = "1" ]; then
  [ -n "$PROVIDER" ] || die "--configure requires --provider"
  [ -n "$BASE_URL" ] || die "--configure requires --base-url"
  [ -n "$MODEL" ] || die "--configure requires --model"
  case "$PROVIDER" in
    *[!a-z0-9-]*|'') die "--provider must be a lowercase hyphenated identifier" ;;
  esac
  case "$API" in
    openai-completions|openai-responses|anthropic-messages|google-generative-ai) ;;
    *) die "--api must be one of openai-completions, openai-responses, anthropic-messages, google-generative-ai" ;;
  esac
  case "$BASE_URL" in
    http://*|https://*) ;;
    *) die "--base-url must start with http:// or https://" ;;
  esac
  case "$API_KEY_ENV" in
    *[!A-Za-z0-9_]*|'') die "--api-key-env must be a POSIX shell identifier" ;;
  esac
  if [ -n "$REASONING_EFFORT" ]; then
    case "$REASONING_EFFORT" in
      off|low|medium|high|xhigh|max) ;;
      *) die "--reasoning-effort must be off, low, medium, high, xhigh or max" ;;
    esac
  fi
fi

if [ "$DO_CONFIGURE" != "1" ] && [ -n "$PROVIDER$BASE_URL$MODEL$REASONING_EFFORT" ]; then
  die "provider options require --configure"
fi

case "$NODE_PREFIX" in
  *"'"*) die "--node-prefix must not contain a single quote" ;;
  *$'\n'*) die "--node-prefix must not contain a newline" ;;
esac

command -v ssh >/dev/null 2>&1 || die "ssh is required"

SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=15 -p "$PORT")
if [ -n "$IDENTITY" ]; then
  SSH_OPTS+=(-i "$IDENTITY")
fi
SSH=(ssh "${SSH_OPTS[@]}")

q() {
  printf '%q' "$1"
}

# --- Local cleanup ----------------------------------------------------------

LOCAL_TMP=""
REMOTE_CRED_JS=""
REMOTE_PATCH_TMP=""

cleanup() {
  if [ -n "$LOCAL_TMP" ]; then
    rm -f "$LOCAL_TMP"
  fi
  if [ -n "$REMOTE_CRED_JS" ]; then
    "${SSH[@]}" "$HOST" "rm -f $(q "$REMOTE_CRED_JS")" >/dev/null 2>&1 || true
  fi
  if [ -n "$REMOTE_PATCH_TMP" ]; then
    "${SSH[@]}" "$HOST" "rm -f $(q "$REMOTE_PATCH_TMP")" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT HUP INT TERM

# --- Remote steps -----------------------------------------------------------

install_body() {
  cat <<'EOS'
set -euo pipefail
node_prefix='@@NODE_PREFIX@@'
if [ -n "$node_prefix" ]; then
  PATH="$node_prefix/bin:$HOME/.local/bin:$PATH"
else
  PATH="$HOME/.local/bin:$PATH"
fi
export PATH
command -v node >/dev/null 2>&1 || {
  printf 'node not found on the login PATH; install Node.js 20+ or pass --node-prefix\n' >&2
  exit 1
}
command -v npm >/dev/null 2>&1 || {
  printf 'npm not found on the login PATH; install npm or pass --node-prefix\n' >&2
  exit 1
}
printf 'node %s, npm %s\n' "$(node -v)" "$(npm -v)"
npm_major="$(npm -v | cut -d. -f1)"
if [ "$npm_major" -ge 11 ]; then
  npm install -g --no-audit --no-fund \
    --allow-scripts=@deepseek-ai/dsh-subprocess-local,koffi,node-pty,protobufjs \
    '@@DSH@@' '@@CLAUDE@@'
else
  npm install -g --no-audit --no-fund '@@DSH@@' '@@CLAUDE@@'
fi
EOS
}

resolve_body() {
  cat <<'EOS'
set -euo pipefail
node_prefix='@@NODE_PREFIX@@'
if [ -n "$node_prefix" ]; then
  PATH="$node_prefix/bin:$HOME/.local/bin:$PATH"
else
  PATH="$HOME/.local/bin:$PATH"
fi
export PATH
command -v node >/dev/null 2>&1 || {
  printf 'node not found on the login PATH; install Node.js 20+ or pass --node-prefix\n' >&2
  exit 1
}
command -v npm >/dev/null 2>&1 || {
  printf 'npm not found on the login PATH; install npm or pass --node-prefix\n' >&2
  exit 1
}
resolve_path() {
  if readlink -f "$1" >/dev/null 2>&1; then
    readlink -f "$1"
  else
    printf '%s\n' "$1"
  fi
}
node_bin="$(resolve_path "$(command -v node)")"
npm_root="$(npm root -g)"
dsh_js="$npm_root/@deepseek-ai/dsh/lib/bin.js"
acp_js="$npm_root/@agentclientprotocol/claude-agent-acp/dist/index.js"
if [ ! -f "$dsh_js" ]; then
  printf 'missing %s; rerun with --install\n' "$dsh_js" >&2
  exit 1
fi
if [ ! -f "$acp_js" ]; then
  printf 'missing %s; rerun with --install\n' "$acp_js" >&2
  exit 1
fi
printf 'HOME=%s\nNODE=%s\nDSH_JS=%s\nACP_JS=%s\nNODE_VERSION=%s\n' \
  "$HOME" "$node_bin" "$dsh_js" "$acp_js" "$("$node_bin" -v)"
EOS
}

# Build the custom provider patch. Values are single-quoted YAML scalars; the
# validated provider/model names need no quoting but stay consistent.
yaml_scalar() {
  printf "'%s'" "${1//\'/\'\'}"
}

build_patch() {
  local patch
  patch="$(cat <<EOF
# Managed by scripts/remote_agent_setup.sh.
- id: agent-default-model
  name: '@deepseek-ai/dsh-agent-default-model'
  config:
    provider: $(yaml_scalar "$PROVIDER")
    model: $(yaml_scalar "$MODEL")
EOF
)"
  if [ -n "$REASONING_EFFORT" ]; then
    patch="$patch
    reasoningEffort: $REASONING_EFFORT"
  fi
  patch="$patch

- id: llm-pi-ai
  name: '@deepseek-ai/dsh-llm-pi-ai'
  config:
    providers:
      $PROVIDER:
        apiKeyEnv: $(yaml_scalar "$API_KEY_ENV")
        api: $API
        baseURL: $(yaml_scalar "$BASE_URL")
        models:
          - id: $(yaml_scalar "$MODEL")
            name: $(yaml_scalar "$MODEL")"
  if [ -n "$REASONING_EFFORT" ]; then
    patch="$patch
            reasoningEfforts:
              off: null
              low: low
              medium: medium
              high: high
              xhigh: xhigh
              max: max"
  fi
  if [ "$DEEPSEEK_COMPAT" = "1" ]; then
    patch="$patch
        compat:
          supportsDeveloperRole: false
          supportsStore: false
          maxTokensField: max_tokens
          requiresReasoningContentOnAssistantMessages: true"
  fi
  patch="$patch

- id: acp
  name: '@deepseek-ai/dsh-acp'
  config:
    provider: $(yaml_scalar "$PROVIDER")
    model: $(yaml_scalar "$MODEL")"
  if [ -n "$REASONING_EFFORT" ]; then
    patch="$patch
    reasoningEffort: $REASONING_EFFORT"
  fi
  printf '%s\n' "$patch"
}

credential_js() {
  cat <<'JS'
const fs = require("fs");
const path = require("path");
const file = process.argv[2];
const name = process.argv[3];
const dshJs = process.argv[4];
const value = fs.readFileSync(0, "utf8").replace(/\r?\n$/, "");
if (value === "") throw new Error("empty API key");
let yaml;
try {
  yaml = require(path.join(path.dirname(dshJs), "..", "node_modules", "yaml"));
} catch {
  yaml = require("yaml");
}
let doc;
try {
  doc = yaml.parseDocument(fs.existsSync(file) ? fs.readFileSync(file, "utf8") : "version: 1\n");
} catch (error) {
  throw new Error(`cannot parse ${file}: ${error.message}`);
}
if (doc.errors.length > 0) throw new Error(`cannot parse ${file}: ${doc.errors[0].message}`);
if (!yaml.isMap(doc.contents)) throw new Error(`${file} is not a YAML mapping`);
if (!doc.has("version")) doc.set("version", 1);
doc.setIn(["refs", name], value);
fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
fs.writeFileSync(file, doc.toString(), { mode: 0o600 });
fs.chmodSync(file, 0o600);
JS
}

probe_adapter() {
  local label="$1"
  local command="$2"
  local request out
  request='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":1}}'
  out="$(printf '%s\n' "$request" | "${SSH[@]}" "$HOST" "$command" 2>/dev/null | head -n 1 || true)"
  if printf '%s' "$out" | grep -Eq '"protocolVersion"[[:space:]]*:[[:space:]]*1'; then
    printf 'ok: %s ACP initialize\n' "$label"
    return 0
  fi
  printf 'error: %s ACP initialize probe failed\n' "$label" >&2
  if [ -n "$out" ]; then
    printf 'first line: %s\n' "$out" >&2
  fi
  printf 'run manually on the remote account:\n  stdin: %s\n  command: %s\n' \
    "$request" "$command" >&2
  return 1
}

# --- 1. Install -------------------------------------------------------------

if [ "$DO_INSTALL" = "1" ]; then
  printf 'install: dsh %s and claude-agent-acp %s\n' "$DSH_VERSION" "$CLAUDE_ACP_VERSION"
  body="$(install_body)"
  body="${body//@@NODE_PREFIX@@/$NODE_PREFIX}"
  body="${body//@@DSH@@/@deepseek-ai/dsh@$DSH_VERSION}"
  body="${body//@@CLAUDE@@/@agentclientprotocol/claude-agent-acp@$CLAUDE_ACP_VERSION}"
  printf '%s\n' "$body" | "${SSH[@]}" "$HOST" 'bash -lc "bash -s"'
fi

# --- 2. Resolve the absolute runtime paths ---------------------------------

body="$(resolve_body)"
body="${body//@@NODE_PREFIX@@/$NODE_PREFIX}"
resolve_out="$(printf '%s\n' "$body" | "${SSH[@]}" "$HOST" 'bash -lc "bash -s"')" \
  || die "could not resolve the remote runtime on $HOST"

REMOTE_HOME="$(printf '%s\n' "$resolve_out" | sed -n 's/^HOME=//p')"
NODE="$(printf '%s\n' "$resolve_out" | sed -n 's/^NODE=//p')"
DSH_JS="$(printf '%s\n' "$resolve_out" | sed -n 's/^DSH_JS=//p')"
ACP_JS="$(printf '%s\n' "$resolve_out" | sed -n 's/^ACP_JS=//p')"
NODE_VERSION="$(printf '%s\n' "$resolve_out" | sed -n 's/^NODE_VERSION=//p')"

[ -n "$REMOTE_HOME" ] || die "remote login shell did not report HOME"
[ -n "$NODE" ] || die "remote login shell did not report node"
[ -n "$DSH_JS" ] || die "remote login shell did not report the DSH entry point"
[ -n "$ACP_JS" ] || die "remote login shell did not report the Claude ACP entry point"
printf 'runtime: node %s at %s\n' "$NODE_VERSION" "$NODE"

CRED_FILE="$REMOTE_HOME/.dsh/.credentials.yaml"

# --- 3. Configure the custom provider route --------------------------------

if [ "$DO_CONFIGURE" = "1" ]; then
  PATCH_DIR="$REMOTE_HOME/.dsh/profiles/acp"
  PATCH_FILE="$PATCH_DIR/cordis.patch.yml"
  existing="$("${SSH[@]}" "$HOST" "cat $(q "$PATCH_FILE") 2>/dev/null || true")"
  meaningful="$(printf '%s\n' "$existing" | sed -e 's/#.*$//' -e 's/[[:space:]]//g' | grep -v '^$' || true)"
  if [ -n "$meaningful" ] && [ "$meaningful" != "[]" ] && [ "$FORCE" != "1" ]; then
    die "$PATCH_FILE already has content; back it up and pass --force to replace it"
  fi

  patch_doc="$(build_patch)"
  LOCAL_TMP="$(mktemp)"
  printf '%s\n' "$patch_doc" > "$LOCAL_TMP"
  REMOTE_PATCH_TMP="$PATCH_DIR/.cordis.patch.yml.tmp.$$"
  "${SSH[@]}" "$HOST" "umask 077; mkdir -p $(q "$PATCH_DIR"); cat > $(q "$REMOTE_PATCH_TMP")" \
    < "$LOCAL_TMP"
  rm -f "$LOCAL_TMP"
  LOCAL_TMP=""

  move_cmd="$(cat <<EOS
set -e
umask 077
file=$(q "$PATCH_FILE")
tmp=$(q "$REMOTE_PATCH_TMP")
if [ -f "\$file" ]; then
  cp -p "\$file" "\$file.bak.\$(date +%s)"
fi
mv "\$tmp" "\$file"
EOS
)"
  "${SSH[@]}" "$HOST" "$move_cmd"
  REMOTE_PATCH_TMP=""

  dump_cmd="$(q "$NODE") $(q "$DSH_JS") --profile acp --dump-config"
  if ! composed="$("${SSH[@]}" "$HOST" "$dump_cmd" 2>&1)"; then
    printf '%s\n' "$composed" >&2
    die "the acp profile failed to compose after writing $PATCH_FILE"
  fi
  printf '%s' "$composed" | grep -Fq -- "provider: $PROVIDER" \
    || die "the composed acp profile does not name provider $PROVIDER"
  printf '%s' "$composed" | grep -Fq -- "$BASE_URL" \
    || die "the composed acp profile does not contain $BASE_URL"
  printf 'configured: acp profile -> %s (%s, model %s)\n' \
    "$PROVIDER" "$API" "$MODEL"
fi

# --- 4. Store the provider key ---------------------------------------------

if [ "$DO_STORE_KEY" = "1" ]; then
  IFS= read -r KEY_VALUE || true
  KEY_VALUE="${KEY_VALUE%$'\r'}"
  [ -n "$KEY_VALUE" ] || die "no API key on stdin; pipe exactly one line"
  LOCAL_TMP="$(mktemp)"
  credential_js > "$LOCAL_TMP"
  REMOTE_CRED_JS="/tmp/monexus-credentials-$$.js"
  "${SSH[@]}" "$HOST" "umask 077; cat > $(q "$REMOTE_CRED_JS")" < "$LOCAL_TMP"
  rm -f "$LOCAL_TMP"
  LOCAL_TMP=""
  cred_cmd="$(q "$NODE") $(q "$REMOTE_CRED_JS") $(q "$CRED_FILE") $(q "$API_KEY_ENV") $(q "$DSH_JS")"
  printf '%s' "$KEY_VALUE" | "${SSH[@]}" "$HOST" "$cred_cmd"
  unset KEY_VALUE
  "${SSH[@]}" "$HOST" "rm -f $(q "$REMOTE_CRED_JS")" >/dev/null 2>&1 || true
  REMOTE_CRED_JS=""
  printf 'stored: %s in %s (mode 600)\n' "$API_KEY_ENV" "$CRED_FILE"
fi

# --- 5. Verify the handshakes ----------------------------------------------

if [ "$PROBE" = "1" ]; then
  probe_adapter dsh "$(q "$NODE") $(q "$DSH_JS") --profile acp"
  probe_adapter claude "$(q "$NODE") $(q "$ACP_JS")"
fi

# --- Report ----------------------------------------------------------------

printf '\nRuntime:\n'
printf '  node:      %s\n' "$NODE"
printf '  dsh args:  %s --profile acp\n' "$DSH_JS"
printf '  claude:    %s\n' "$ACP_JS"
if [ "$DO_CONFIGURE" = "1" ]; then
  printf '  route:     %s (%s), model %s\n' "$PROVIDER" "$API" "$MODEL"
  if [ "$DO_STORE_KEY" != "1" ]; then
    note "the route stays keyless until $API_KEY_ENV is stored (--store-key or the DSH Models page)"
  fi
elif [ "$DO_STORE_KEY" = "1" ]; then
  note "the stored ref must match apiKeyEnv in $REMOTE_HOME/.dsh/profiles/acp/cordis.patch.yml"
fi
printf '\nAgent form (launch kind ACP):\n'
printf '  command:       %s\n' "$NODE"
printf '  args (dsh):    %s --profile acp\n' "$DSH_JS"
printf '  args (claude): %s\n' "$ACP_JS"
printf '\nNext:\n'
printf '  1. Manage -> Bots -> Agents: create an Agent with the fields above.\n'
printf '  2. monexus stop, then MONEXUS_AGENT_SSH=1 monexus start.\n'
printf '  3. Open a Chat on the remote workspace and send a message.\n'
