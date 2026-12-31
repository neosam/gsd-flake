{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  makeWrapper,
  nodejs_24,
}:

# GSD continues as "GSD Core" at open-gsd/gsd-core (npm: @opengsd/gsd-core),
# the community continuation after the original gsd-build/get-shit-done was
# abandoned (the creator rug-pulled a $GSD token and vanished). The old
# gsd-build repo is locked and archived; do not point this back at it.
buildNpmPackage rec {
  pname = "gsd-core";
  version = "1.26.0";

  src = fetchFromGitHub {
    owner = "open-gsd";
    repo = "gsd-core";
    rev = "v${version}";
    hash = "sha256-1lCujvKxPjnGuYjPzxC0OVr1yKrq7ZbqCVxgD73q0CE=";
  };

  nodejs = nodejs_24;

  npmDepsHash = "sha256-9+fw3p6n+MWstwLXo9SvlYfn7wYCu1NbUdD1HlTr238=";

  # ADR-457 "build-at-publish": the runtime .cjs under gsd-core/bin/lib/ is
  # compiled from src/*.cts by `tsc` and is gitignored. The full `build`
  # script runs generate:identity, build:lib (tsc), the gen:* generators
  # (section-manifest, context-index, plugin-skills, loop-host-contract,
  # capability-registry) and build:hooks — all pure local Node/tsc steps
  # that run inside the Nix sandbox without network access, so no prebuilt
  # artifacts are needed.
  npmBuildScript = "build";

  dontNpmCheck = true;

  nativeBuildInputs = [ makeWrapper ];

  # The bundled installer (bin/install.js) copies payload files with
  # fs.copyFileSync straight from its own package tree. copyFileSync propagates
  # the source file's mode to the destination, and in the Nix store every source
  # file is mode 0444 (read-only). install.js copies several files more than once
  # per run (e.g. gsd-core/bin/shared/model-catalog.json — once in the bulk tree
  # copy, once in an explicit shared-payload loop); the second copy then fails
  # with EACCES because the just-written destination is itself read-only. This
  # breaks *every* `gsd-core` install/update run against a Nix-built package,
  # whereas a plain npm checkout has writable (0644) sources and never hits it.
  #
  # Wrap copyFileSync so it makes an existing destination owner-writable before
  # overwriting and leaves every copied file owner-writable afterwards, while
  # preserving the remaining mode bits (e.g. the +x on launcher scripts). The
  # require('fs') cache is shared, so mutating the module object patches all
  # `fs.copyFileSync(...)` call sites in install.js.
  postPatch = ''
    substituteInPlace bin/install.js \
      --replace-fail "const crypto = require('crypto');" \
        "const crypto = require('crypto');
// nix: tolerate read-only Nix-store sources in fs.copyFileSync (EACCES on overwrite)
{ const _fs = require('fs'); const _copy = _fs.copyFileSync; _fs.copyFileSync = function (src, dest, mode) { try { if (_fs.existsSync(dest)) _fs.chmodSync(dest, _fs.statSync(dest).mode | 0o200); } catch (_e) {} _copy.call(_fs, src, dest, mode); try { _fs.chmodSync(dest, _fs.statSync(dest).mode | 0o200); } catch (_e) {} }; }"
  '';

  # The "gsd_run" bin is a POSIX-sh launcher that resolves its own location and
  # delegates to gsd-tools.cjs. buildNpmPackage's bin handling wraps every bin
  # entry as a `node` invocation, which breaks the sh script. Replace it with a
  # wrapper that calls gsd-tools.cjs directly — functionally identical, since
  # gsd_run's only job is `exec node <dir>/gsd-tools.cjs "$@"`.
  #
  # All three bins additionally get a GSD_INSTALLER_MIGRATION_RESOLVE=keep
  # default: since 1.6.0 the "2026-05-11-first-time-baseline-scan" installer
  # migration classifies Nix-store payload (gsd_run, gsd-tools.cjs) as
  # "stale-gsd-looking" and demands a per-file keep/remove decision. Without
  # a TTY the installer aborts — blocking every non-interactive install/update
  # (including `gsd-core --version`). --set-default keeps the user's own value
  # if they set GSD_INSTALLER_MIGRATION_RESOLVE explicitly.
  postInstall = ''
    for bin in gsd-core gsd-tools; do
      wrapProgram $out/bin/$bin \
        --set-default GSD_INSTALLER_MIGRATION_RESOLVE keep
    done

    rm -f $out/bin/gsd_run
    makeWrapper ${nodejs_24}/bin/node $out/bin/gsd_run \
      --add-flags "$out/lib/node_modules/@opengsd/gsd-core/gsd-core/bin/gsd-tools.cjs" \
      --set-default GSD_INSTALLER_MIGRATION_RESOLVE keep
  '';

  meta = {
    description = "Meta-prompting and context engineering framework for Claude Code, OpenCode, Gemini and Codex";
    homepage = "https://github.com/open-gsd/gsd-core";
    license = lib.licenses.mit;
    mainProgram = "gsd-core";
    platforms = lib.platforms.unix;
  };
}
