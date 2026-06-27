#!/usr/bin/env bash
# dev-sandbox.sh — Run a dev command in a bubblewrap sandbox that cannot see
# your real $HOME (SSH keys, ~/.npmrc, ~/.aws, browser cookies, other projects).
#
# Motivation: Nix's build sandbox already protects you at *install* time
# (buildNpmPackage runs offline with no $HOME access). But once you run a dev
# server / CLI — `npm run dev`, `cargo run`, the tool itself — that code runs as
# you, with full access to your home directory. A supply-chain payload in a
# dependency executes at THAT point. This wrapper closes that runtime gap:
# the sandboxed process sees only the project directory and the Nix store, and
# gets a fresh empty $HOME.
#
# It does NOT make you invincible: the project directory is writable inside the
# sandbox (you need that to develop), so malicious code could still tamper with
# the repo, and — with networking enabled — exfiltrate the repo contents. What
# it removes from reach: SSH/GPG keys, cloud credentials, npm/git tokens,
# unrelated projects, and the rest of your system config.
#
# Usage:
#   dev-sandbox.sh [options]                 # enter an interactive sandbox shell
#   dev-sandbox.sh [options] -- <command>    # run a single command, then exit
#
# With no command given it drops you into an interactive shell inside the
# sandbox — like `nix develop`, but isolated from your real $HOME. Type `exit`
# to leave.
#
# Options:
#   --net          Allow network access (default: enabled — most dev tools
#                  need the npm registry, APIs, localhost ports).
#   --no-net       Block all network access (strictest; many tools will fail).
#   --project DIR  Project directory to expose read-write (default: $PWD).
#   --ro           Mount the project directory read-only.
#   -h, --help     Show this help.
#
# Examples:
#   dev-sandbox.sh                           # interactive sandbox shell
#   dev-sandbox.sh -- npm run dev
#   dev-sandbox.sh --no-net -- npm ci
#   dev-sandbox.sh --project ~/code/foo -- cargo test
#
# Exit codes:
#   0   command succeeded
#   2   usage error
#   127 bwrap not found
#   *   the wrapped command's own exit code otherwise
set -euo pipefail

PROG="${0##*/}"

die() { printf '%s: %s\n' "$PROG" "$*" >&2; exit 2; }

usage() {
  # Print the leading comment block (lines starting with #) as help text.
  sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

# --- Argument parsing --------------------------------------------------------
allow_net=1          # default: network on
project="$PWD"
project_mode="rw"

while [ $# -gt 0 ]; do
  case "$1" in
    --net)     allow_net=1; shift ;;
    --no-net)  allow_net=0; shift ;;
    --ro)      project_mode="ro"; shift ;;
    --project)
      [ $# -ge 2 ] || die "--project requires a directory argument"
      project="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    --) shift; break ;;
    -*) die "unknown option: $1 (use -- before the command)" ;;
    *)  break ;;  # first non-option = start of command (no -- given)
  esac
done

# No command given → drop into an interactive shell inside the sandbox.
# Prefer the user's $SHELL, fall back to bash. `-i` makes it interactive.
if [ $# -eq 0 ]; then
  set -- "${SHELL:-bash}" -i
fi

# --- Preconditions -----------------------------------------------------------
command -v bwrap >/dev/null 2>&1 || { echo "$PROG: bwrap (bubblewrap) not found in PATH" >&2; exit 127; }

[ -d "$project" ] || die "project directory does not exist: $project"
# Resolve to an absolute, canonical path so the bind mount is unambiguous.
project="$(cd "$project" && pwd -P)"

# --- Build a fresh, empty $HOME ---------------------------------------------
# A throwaway tmpdir becomes the sandbox's HOME. It is removed on exit, so any
# credentials a payload tries to drop there vanish with the process.
fake_home="$(mktemp -d "${TMPDIR:-/tmp}/dev-sandbox-home.XXXXXX")"
cleanup() { rm -rf "$fake_home"; }
trap cleanup EXIT INT TERM

# --- Assemble bwrap arguments ------------------------------------------------
# Strategy: start from a read-only view of the system (so tools resolve), then
# overlay a private /tmp, a private empty $HOME, and the project dir rw.
bwrap_args=(
  --ro-bind /nix /nix              # Nix store: all binaries & libs live here
  --ro-bind /etc /etc              # resolv.conf, ssl certs, passwd, etc.
  --proc /proc
  --dev /dev
  --tmpfs /tmp                     # private, empty /tmp
  --tmpfs "$HOME"                  # hide the *path* of the real home...
  --bind "$fake_home" "$HOME"      # ...and back it with a throwaway empty dir
  --setenv HOME "$HOME"
  --bind "$project" "$project"     # the project, read-write...
  --chdir "$project"
  --unshare-all                    # new namespaces: pid, ipc, uts, cgroup, net...
  --die-with-parent
)

# --ro overrides the project mount to read-only.
if [ "$project_mode" = "ro" ]; then
  bwrap_args+=( --ro-bind "$project" "$project" )
fi

# --unshare-all also unshares the network namespace, which BLOCKS network.
# To allow network we must share the host net namespace back in.
if [ "$allow_net" -eq 1 ]; then
  bwrap_args+=( --share-net )
fi

# /run holds NixOS bits that some tools need at runtime — notably
# /run/current-system and a resolv.conf symlink target for DNS. Bind it
# read-only when present so networked tools resolve names; skip silently
# otherwise (e.g. minimal environments) rather than failing the launch.
[ -d /run ] && bwrap_args+=( --ro-bind /run /run )

exec bwrap "${bwrap_args[@]}" -- "$@"
