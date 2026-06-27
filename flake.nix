{
  description = "Get Shit Done (GSD) — Meta-prompting framework for Claude Code";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        gsd = pkgs.callPackage ./package.nix { };
        sandbox = pkgs.callPackage ./sandbox.nix { };
      in
      {
        packages.default = gsd;
        packages.gsd = gsd;
        packages.sandbox = sandbox;

        apps.default = {
          type = "app";
          program = "${gsd}/bin/gsd-core";
        };
        apps.gsd-core = {
          type = "app";
          program = "${gsd}/bin/gsd-core";
        };
        apps.sandbox = {
          type = "app";
          program = "${sandbox}/bin/dev-sandbox";
        };
        apps.gsd-tools = {
          type = "app";
          program = "${gsd}/bin/gsd-tools";
        };
        apps.gsd-run = {
          type = "app";
          program = "${gsd}/bin/gsd_run";
        };

        # Smoke test: build the package and assert each of the three binaries
        # actually runs and reports the expected output. `nix flake check` runs
        # this; a regression in the build strategy or bin wrapping fails here.
        checks.gsd-binaries = pkgs.runCommand "gsd-binaries-test" { } ''
          echo "checking gsd-core --help reports GSD Core..."
          ${gsd}/bin/gsd-core --help | grep -q "GSD Core"

          echo "checking gsd-tools current-timestamp emits a timestamp..."
          ${gsd}/bin/gsd-tools current-timestamp | grep -q '"timestamp"'

          echo "checking gsd_run delegates to gsd-tools..."
          ${gsd}/bin/gsd_run current-timestamp | grep -q '"timestamp"'

          touch $out
        '';
      }
    );
}
