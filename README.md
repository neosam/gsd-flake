# gsd-flake

A Nix flake for [GSD Core](https://github.com/open-gsd/gsd-core) (npm `@opengsd/gsd-core`) v1.11.0 — a meta-prompting, context-engineering and spec-driven development framework for Claude Code, OpenCode, Gemini, Codex, Cursor, and other AI coding agents.

> **Note on the move:** GSD was originally published as `gsd-build/get-shit-done`
> (npm `get-shit-done-cc`). After the original creator rug-pulled a `$GSD` crypto
> token and abandoned the project, the community continuation `open-gsd/gsd-core`
> became the active home (same MIT-licensed code, mirrored history). The old
> `gsd-build` repo is locked. This flake tracks the new upstream.

## What you get

Three CLI binaries:

- `gsd-core` — the installer that adds GSD into a project (also exposed as `nix run .`)
- `gsd-tools` — the runtime tool dispatcher used by GSD workflows (`agent`, `commit`, `phase`, `verify`, …)
- `gsd-run` — standalone launcher that delegates to `gsd-tools` (for fresh-shell workflow blocks)
- `gsd-mcp-server` — stdio JSON-RPC 2.0 MCP server (since 1.11.0) so MCP-consuming hosts can drive GSD

## Quick start

Run without installing:

```bash
nix run github:neosam/gsd-flake -- --help
```

Install into a profile:

```bash
nix profile install github:neosam/gsd-flake
```

Use the tool dispatcher directly:

```bash
nix run github:neosam/gsd-flake#gsd-tools -- current-timestamp
```

## Use as a flake input

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    gsd.url = "github:neosam/gsd-flake";
    gsd.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, gsd, ... }: {
    # NixOS:
    nixosConfigurations.your-host = nixpkgs.lib.nixosSystem {
      modules = [{
        environment.systemPackages = [ gsd.packages.x86_64-linux.default ];
      }];
    };

    # Home-Manager:
    # home.packages = [ gsd.packages.${pkgs.system}.default ];
  };
}
```

## Build strategy

GSD Core uses an ADR-457 "build-at-publish" layout: the runtime `.cjs` files under
`gsd-core/bin/lib/` are compiled from TypeScript sources in `src/*.cts` by `tsc`
and are gitignored. `buildNpmPackage` runs the package's full `build` script
(`generate:identity`, `build:lib`, the `gen:*` generators and `build:hooks`) —
all pure local Node/`tsc` steps that work inside the network-isolated Nix sandbox.
No prebuilt artifacts from the npm registry are needed.

The `gsd_run` bin ships as a POSIX-`sh` launcher; `buildNpmPackage` wraps every
bin as a `node` invocation, so `postInstall` replaces it with a wrapper that
calls `gsd-tools.cjs` directly (functionally identical to what `gsd_run` does).

## Updating to a new version

Two hashes are pinned in `package.nix`:

- `src.hash` — GitHub source tarball
- `npmDepsHash` — root `node_modules` derivation

When bumping `version`, replace each with `lib.fakeHash` and run `nix build`
repeatedly; Nix prints the correct hash on each mismatch. Patch them in one at a
time. (Or precompute: `nix-prefetch-url --unpack <tag tarball>` for the source,
`nix run nixpkgs#prefetch-npm-deps -- package-lock.json` for the deps.)

## Files

- `flake.nix` — flake inputs (`nixpkgs`, `flake-utils`) and outputs (`packages`, `apps`, `checks`)
- `package.nix` — the `buildNpmPackage` derivation
- `flake.lock` — pinned input revisions

## License

This flake is licensed under the [MIT License](LICENSE). GSD itself is MIT-licensed by TÂCHES (see [upstream](https://github.com/open-gsd/gsd-core)).
