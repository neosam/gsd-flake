{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  makeWrapper,
  nodejs_22,
}:

# GSD continues as "GSD Core" at open-gsd/gsd-core (npm: @opengsd/gsd-core),
# the community continuation after the original gsd-build/get-shit-done was
# abandoned (the creator rug-pulled a $GSD token and vanished). The old
# gsd-build repo is locked and archived; do not point this back at it.
buildNpmPackage rec {
  pname = "gsd-core";
  version = "1.6.0";

  src = fetchFromGitHub {
    owner = "open-gsd";
    repo = "gsd-core";
    rev = "v${version}";
    hash = "sha256-PtDyK+JTna+vl+7WJKCkCLSex0csYLdAoOsj1fln8gQ=";
  };

  nodejs = nodejs_22;

  npmDepsHash = "sha256-37LdyPshBLugCxpcSI9eImsR12PoAQC+7IUBj8U3Fps=";

  # ADR-457 "build-at-publish": the runtime .cjs under gsd-core/bin/lib/ is
  # compiled from src/*.cts by `tsc` and is gitignored. The full `build`
  # script runs generate:identity, build:lib (tsc), the gen:* generators and
  # build:hooks — all pure local Node/tsc steps that run inside the Nix
  # sandbox without network access, so no prebuilt artifacts are needed.
  npmBuildScript = "build";

  dontNpmCheck = true;

  nativeBuildInputs = [ makeWrapper ];

  # The "gsd_run" bin is a POSIX-sh launcher that resolves its own location and
  # delegates to gsd-tools.cjs. buildNpmPackage's bin handling wraps every bin
  # entry as a `node` invocation, which breaks the sh script. Replace it with a
  # wrapper that calls gsd-tools.cjs directly — functionally identical, since
  # gsd_run's only job is `exec node <dir>/gsd-tools.cjs "$@"`.
  postInstall = ''
    rm -f $out/bin/gsd_run
    makeWrapper ${nodejs_22}/bin/node $out/bin/gsd_run \
      --add-flags "$out/lib/node_modules/@opengsd/gsd-core/gsd-core/bin/gsd-tools.cjs"
  '';

  meta = {
    description = "Meta-prompting and context engineering framework for Claude Code, OpenCode, Gemini and Codex";
    homepage = "https://github.com/open-gsd/gsd-core";
    license = lib.licenses.mit;
    mainProgram = "gsd-core";
    platforms = lib.platforms.unix;
  };
}
