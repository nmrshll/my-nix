#!/usr/bin/env bash
# Run from my-nix. No Apple bundles or direnv installation required.
set -eu
enabled=$(nix eval --raw --impure --file tests/xcode.nix helper)
disabled=$(nix eval --raw --impure --file tests/xcode.nix disabledHelper)
watch_file() { :; }
nix_direnv_disallow_fallback() { calls+=fallback; }
nix() {
  [[ "$*" == "run --impure --override-input my-nix path:/test .#provision-xcode -- --non-interactive" ]] || exit 1
  calls+=provision
  return "$statusCode"
}
use() {
  [[ "$*" == "flake . --impure --override-input my-nix path:/test" ]] || exit 1
  calls+=shell
}
flags=(--impure --override-input my-nix path:/test)
source "$enabled"
calls=
statusCode=1
if use_my_nix "${flags[@]}"; then exit 1; fi
[[ $calls == fallbackprovision ]]
calls=
statusCode=0
use_my_nix "${flags[@]}"
[[ $calls == fallbackprovisionshell ]]
source "$disabled"
calls=
use_my_nix "${flags[@]}"
[[ $calls == shell ]]
