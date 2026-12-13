#!/usr/bin/env bash
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
cat >flake.nix <<'NIX'
{
  inputs.my-nix.url = "path:./placeholder";
  inputs.nixpkgs.follows = "my-nix/nixpkgs";
  outputs = inputs@{ my-nix, ... }: my-nix.inputs.fp.lib.mkFlake {
    inherit inputs;
  } {
    systems = [ builtins.currentSystem ];
    imports = [ my-nix.flakeModules.devShell ];
    perSystem.myDevShell = {
      buildInputs = throw "cleanup forced the dev shell";
      cleanups = {
        shared = { sharedCache = "cargo"; script = "touch shared"; };
        absent = { type = "file"; path = "missing"; };
        fail.script = "if [ -f fail ]; then exit 1; fi";
        generated = { type = "dir"; path = "generated"; };
      };
    };
  };
}
NIX
run_cleanup() {
  nix run --impure --no-write-lock-file --override-input my-nix "path:$repo" .#cleanup
}
mkdir generated
MKSPACE_GLOBAL_CLEANUPS="npm:cargo:kache" run_cleanup
test ! -e generated
test ! -e shared
MKSPACE_GLOBAL_CLEANUPS="other-cargo" run_cleanup
test -e shared
mkdir generated
touch fail
if run_cleanup; then exit 1; fi
test ! -e generated
