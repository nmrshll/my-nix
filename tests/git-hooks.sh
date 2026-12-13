#!/usr/bin/env bash
set -euo pipefail
module=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
cd "$tmp"
git init -q -b main
git lfs install --local
cp .git/hooks/pre-push original
cat >flake.nix <<'NIX'
{
  inputs.my-nix.url = "path:./placeholder";
  inputs.nixpkgs.follows = "my-nix/nixpkgs";
  outputs = inputs@{ my-nix, ... }: my-nix.inputs.fp.lib.mkFlake {
    inherit inputs;
  } {
    systems = [ builtins.currentSystem ];
    imports = [ my-nix.flakeModules.devShell ];
    perSystem = { lib, pkgs, ... }:
      let
        mode = builtins.getEnv "MODE";
        enabled = mode == "full" || mode == "update";
      in {
        imports = [ {
          myDevShell.git.hooks = lib.optionalAttrs (mode != "") {
            pre-push.module = {
              enable = lib.mkDefault true;
              order = 10;
              runtimeInputs = [ pkgs.coreutils ];
              script = ''
                printf "module %s %s\\n" "$1" "$2" >> order
                cat > first
                export PRIVATE=1
                if [ -f stop ]; then exit 23; fi
              '';
            };
          };
        } ];
        myDevShell = {
          buildInputs = lib.mkForce [];
          shellHooks = lib.mkForce { project = "export PROJECT_SHELL=ready"; };
          git.lfs.enable = enabled;
          git.hooks = lib.optionalAttrs (mode != "") {
            pre-push = {
              module.enable = enabled;
              z.enable = enabled;
              z.script = ''test -z "''${PRIVATE:-}"; echo z >> order; cat > last'';
              a = { enable = enabled; failOnError = false; script = "echo a >> order; exit 3"; };
              disabled = { enable = false; script = "exit 45"; };
            };
            pre-commit.check = { enable = enabled; script = "echo ${mode} > result-hook"; };
          };
        };
      };
  };
}
NIX
git add -- flake.nix
enter() {
  MODE="$1" nix develop --offline --impure --no-write-lock-file --override-input my-nix "path:$module" \
    --command sh -ec 'test "$PROJECT_SHELL" = ready'
}
enter ""
test ! -e .git/my-nix-hooks
cmp original .git/hooks/pre-push
printf '#!/bin/sh\nexit 7\n' > .git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
if enter full; then exit 1; fi
test ! -e .git/my-nix-hooks
cmp original .git/hooks/pre-push
mv .git/hooks/pre-commit .git/hooks/commit-msg
enter full
test -L .git/my-nix-hooks
test -L .git/hooks/pre-push
test -x .git/hooks/pre-commit
test ! -e '$GIT_DIR'
test "$(git rev-parse --git-path hooks)" = .git/hooks
enter full
git hook run pre-commit
test "$(cat result-hook)" = full
before=$(readlink .git/my-nix-hooks)
enter update
test "$before" != "$(readlink .git/my-nix-hooks)"
git hook run pre-commit
test "$(cat result-hook)" = update
nix-store --query --roots "$(readlink .git/my-nix-hooks)" | grep -F my-nix-hooks
git init -q --bare receiver.git
git remote add origin "$tmp/receiver.git"
printf 'refs/heads/main %040d refs/heads/main %040d\n' 0 0 > refs
touch stop
if git hook run --to-stdin=refs pre-push -- origin "$tmp/receiver.git"; then exit 1; fi
cmp refs first
test ! -e last
rm stop
: > order
git hook run --to-stdin=refs pre-push -- origin "$tmp/receiver.git"
printf 'module origin %s/receiver.git\na\nz\n' "$tmp" > expected
cmp expected order
cmp first last
enter disabled
test ! -e .git/hooks/pre-commit
test ! -e .git/my-nix-hooks
test -x .git/hooks/commit-msg
cmp original .git/hooks/pre-push
echo 'Git hook checks passed'
