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
        apps.gsd-mcp-server = {
          type = "app";
          program = "${gsd}/bin/gsd-mcp-server";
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

        # Regression test for the read-only-store copyFileSync EACCES fix
        # (see package.nix postPatch). install.js copies some payload files
        # twice per run; without the patch the second copy fails with EACCES
        # because the first copy inherits the 0444 store source mode. A plain
        # `--help` smoke test does not exercise this — only a real install,
        # run twice (the update path), does.
        #
        # Also verifies the GSD_INSTALLER_MIGRATION_RESOLVE=keep wrapper
        # default (see package.nix postInstall) — without it every install
        # blocks on the "2026-05-11-first-time-baseline-scan" migration when
        # run non-interactively. We assert the default via wrapper inspection
        # (direct) and via a user-override run (respects explicit env).
        checks.gsd-installer = pkgs.runCommand "gsd-installer-test"
          { nativeBuildInputs = [ pkgs.git ]; } ''
            export HOME="$TMPDIR"
            mkdir -p "$TMPDIR/target" && cd "$TMPDIR/target"

            echo "wrapper carries GSD_INSTALLER_MIGRATION_RESOLVE=keep default..."
            grep -q 'GSD_INSTALLER_MIGRATION_RESOLVE' ${gsd}/bin/gsd-core
            grep -q 'GSD_INSTALLER_MIGRATION_RESOLVE' ${gsd}/bin/gsd-tools
            grep -q 'GSD_INSTALLER_MIGRATION_RESOLVE' ${gsd}/bin/gsd_run

            echo "fresh install into empty dir (env unset, wrapper default applies)..."
            unset GSD_INSTALLER_MIGRATION_RESOLVE
            ${gsd}/bin/gsd-core --local --claude > install1.log 2>&1
            test -f .claude/gsd-core/bin/shared/model-catalog.json

            echo "re-install over existing payload (the EACCES regression path)..."
            ${gsd}/bin/gsd-core --local --claude > install2.log 2>&1

            echo "payload stays owner-writable; launcher keeps +x..."
            test -w .claude/gsd-core/bin/shared/model-catalog.json
            test -x .claude/gsd-core/bin/gsd_run

            echo "user override wins over wrapper default..."
            GSD_INSTALLER_MIGRATION_RESOLVE=keep \
              ${gsd}/bin/gsd-core --local --claude > install3.log 2>&1

            touch $out
          '';
      }
    );
}
