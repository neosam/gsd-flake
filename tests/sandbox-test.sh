#!/usr/bin/env bash
# tests/sandbox-test.sh — Verify the dev-sandbox actually isolates $HOME while
# keeping the project dir and /nix usable. Run directly: tests/sandbox-test.sh
#
# These are behavioural tests: each one runs a command *inside* the sandbox via
# `dev-sandbox -- <cmd>` and checks what the sandboxed process can and cannot
# see. We deliberately plant a secret in the real $HOME and assert it is
# invisible from inside.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
SANDBOX="$REPO_ROOT/dev-sandbox.sh"

pass=0
fail=0
ok()   { printf '  \033[32mPASS\033[0m %s\n' "$1"; pass=$((pass+1)); }
bad()  { printf '  \033[31mFAIL\033[0m %s\n' "$1"; fail=$((fail+1)); }

# bwrap is required; skip cleanly (not fail) if it is unavailable.
if ! command -v bwrap >/dev/null 2>&1; then
  echo "SKIP: bwrap not found in PATH — cannot run sandbox tests"
  exit 0
fi

echo "Running dev-sandbox isolation tests..."

# --- Sanity: the sandbox must actually launch ------------------------------
# Without this, a bwrap launch failure makes every "is X hidden?" check pass
# for the wrong reason (the command never ran), giving false confidence.
if ! "$SANDBOX" --project "$REPO_ROOT" -- true 2>/tmp/sandbox-sanity.err; then
  echo "ABORT: sandbox failed to launch a trivial command:"
  sed 's/^/    /' /tmp/sandbox-sanity.err
  rm -f /tmp/sandbox-sanity.err
  exit 1
fi
rm -f /tmp/sandbox-sanity.err
ok "sandbox launches a trivial command"

# --- Fixture: a secret in the *real* home that must NOT leak ----------------
secret_file="$HOME/.dev-sandbox-test-secret-$$"
echo "TOP-SECRET-$$" > "$secret_file"
trap 'rm -f "$secret_file"' EXIT

# 1. The project directory is visible and readable inside the sandbox.
if out="$("$SANDBOX" --project "$REPO_ROOT" -- cat /etc/os-release 2>/dev/null)" \
   && "$SANDBOX" --project "$REPO_ROOT" -- test -f flake.nix; then
  ok "project directory is mounted (flake.nix visible)"
else
  bad "project directory should be mounted but flake.nix not found"
fi

# 2. /nix is visible (tools resolve).
if "$SANDBOX" --project "$REPO_ROOT" -- test -d /nix/store; then
  ok "/nix/store is visible inside the sandbox"
else
  bad "/nix/store should be visible inside the sandbox"
fi

# 3. The real \$HOME secret is NOT readable inside the sandbox.
if "$SANDBOX" --project "$REPO_ROOT" -- cat "$secret_file" >/dev/null 2>&1; then
  bad "real \$HOME secret leaked into the sandbox!"
else
  ok "real \$HOME secret is hidden from the sandbox"
fi

# 4. No sensitive dotfiles from the real home are visible inside the sandbox.
#    (The throwaway $HOME may contain an empty path-prefix dir when the project
#    lives under $HOME — that is harmless; what matters is that real dotfiles
#    like .ssh / .npmrc / .aws are absent.)
leaked_dotfiles="$("$SANDBOX" --project "$REPO_ROOT" -- sh -c \
  'for d in .ssh .npmrc .aws .gnupg .config; do [ -e "$HOME/$d" ] && echo "$d"; done' 2>/dev/null)"
if [ -z "$leaked_dotfiles" ]; then
  ok "no sensitive dotfiles (.ssh/.npmrc/.aws/...) visible in sandbox"
else
  bad "sensitive dotfiles leaked into sandbox: $leaked_dotfiles"
fi

# 4b. Sibling directories under the real home are NOT visible. We create a
#     sentinel sibling next to the repo and assert the sandbox cannot see it.
sibling="$(dirname "$REPO_ROOT")/.dev-sandbox-sibling-$$"
mkdir -p "$sibling"
trap 'rm -f "$secret_file"; rmdir "$sibling" 2>/dev/null' EXIT
if "$SANDBOX" --project "$REPO_ROOT" -- test -d "$sibling" 2>/dev/null; then
  bad "a sibling directory under \$HOME is visible inside the sandbox!"
else
  ok "sibling directories under \$HOME are hidden from the sandbox"
fi

# 5. Writing to \$HOME inside the sandbox does NOT touch the real home.
"$SANDBOX" --project "$REPO_ROOT" -- sh -c 'echo x > "$HOME/should-not-persist"' 2>/dev/null
if [ ! -e "$HOME/should-not-persist" ]; then
  ok "writes to sandbox \$HOME do not reach the real home"
else
  bad "a write inside the sandbox leaked to the real home!"
  rm -f "$HOME/should-not-persist"
fi

# 6. --ro makes the project read-only.
if "$SANDBOX" --ro --project "$REPO_ROOT" -- sh -c 'echo x > ro-probe' 2>/dev/null; then
  bad "--ro should make the project read-only but a write succeeded"
  rm -f "$REPO_ROOT/ro-probe"
else
  ok "--ro mounts the project read-only"
fi

# 7. --no-net blocks the network; default allows it (loopback presence check).
if "$SANDBOX" --no-net --project "$REPO_ROOT" -- sh -c 'exec 3<>/dev/tcp/1.1.1.1/53' 2>/dev/null; then
  bad "--no-net should block network but a connection opened"
else
  ok "--no-net blocks outbound network"
fi

echo
echo "Results: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
