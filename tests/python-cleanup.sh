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
  outputs = inputs@{ my-nix, ... }: my-nix.inputs.fp.lib.mkFlake { inherit inputs; } {
    systems = [ builtins.currentSystem ];
    imports = [ my-nix.flakeModules.devShell my-nix.flakeModules.python ];
  };
}
NIX
export PIP_CACHE_DIR="$tmp/pip" UV_CACHE_DIR="$tmp/uv" PIP_CONFIG_FILE=/dev/null
mkdir -p pip/wheels uv .venv
touch pip/wheels/example-1.0-py3-none-any.whl uv/example .venv/keep
run_cleanup() {
  MKSPACE_GLOBAL_CLEANUPS="$1" nix run --impure --no-write-lock-file \
    --override-input my-nix "path:$repo" .#cleanup
}
run_cleanup pip:uv
test -e uv/example
test -e pip/wheels/example-1.0-py3-none-any.whl
run_cleanup uv
test ! -e pip/wheels/example-1.0-py3-none-any.whl
test -e uv/example
run_cleanup ""
test ! -e uv/example
test -e .venv/keep
