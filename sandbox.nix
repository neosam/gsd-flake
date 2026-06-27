{
  lib,
  writeShellScriptBin,
  bubblewrap,
  coreutils,
  bashInteractive,
}:

# A bubblewrap-based runtime sandbox. Unlike Nix's *build* sandbox (which only
# protects you while a package is built), this isolates a *running* dev process
# from your real $HOME — so a supply-chain payload in a dependency, executed at
# `npm run dev` / `cargo run` time, cannot read your SSH keys, ~/.npmrc, cloud
# credentials, or other projects. Only the current directory and the bits of the
# system needed to run tools (/nix, /etc, /proc, /dev) are visible; $HOME is a
# throwaway empty directory. Run it with `nix run .#sandbox`.
#
# The shell logic lives in ./dev-sandbox.sh; we just put bubblewrap and
# coreutils on PATH so it works regardless of the caller's environment.
writeShellScriptBin "dev-sandbox" ''
  export PATH=${lib.makeBinPath [ bubblewrap coreutils bashInteractive ]}:$PATH
  ${builtins.readFile ./dev-sandbox.sh}
''
