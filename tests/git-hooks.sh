#!/usr/bin/env bash
# Exercise native defaults and opt-in behavior through the actual Nix DevShell.
set -euo pipefail
module=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
cd "$tmp"
git init -q -b main
mkdir -p .config/git/hooks .githooks
printf '#!/bin/sh\necho ran > hook-result\n' > .config/git/hooks/pre-commit
chmod +x .config/git/hooks/pre-commit
cp .config/git/hooks/pre-commit .githooks/pre-commit
git add -- .config/git/hooks .githooks
cat >flake.nix <<'NIX'
{
  inputs.my-nix.url = "path:./placeholder";
  inputs.nixpkgs.follows = "my-nix/nixpkgs";
  outputs = inputs@{ my-nix, ... }: my-nix.inputs.fp.lib.mkFlake {
    inherit inputs;
  } {
    systems = [ builtins.currentSystem ];
    imports = [ my-nix.flakeModules.devShell ];
    perSystem = { lib, ... }: {
      myDevShell = {
        buildInputs = lib.mkForce [];
        shellHooks = lib.mkForce { project = "export PROJECT_SHELL=ready"; };
        git.hooks = lib.optionalAttrs (builtins.getEnv "OPT_IN" == "1") {
          path = ".config/git/hooks";
        };
      };
    };
  };
}
NIX
git add -- flake.nix
enter() {
  nix develop --offline --impure --no-write-lock-file --override-input my-nix "path:$module" \
    --command sh -c 'test "$PROJECT_SHELL" = ready'
}
enter
test "$(git rev-parse --git-path hooks)" = .git/hooks
test ! -e '$GIT_DIR'
export OPT_IN=1
enter
test "$(git config --local --get core.hooksPath)" = .config/git/hooks
git hook run pre-commit
test -e hook-result
enter
test ! -e .git/hooks/pre-commit
git config --local --unset core.hooksPath
# Exercise errors directly so a shell startup warning cannot mask a failed check.
activate() { python3 "$module/modules/git-hooks.py" "$@"; }
reject() { if activate "$@"; then echo "unexpected success: $*" >&2; exit 1; fi; }
reject '$GIT_DIR/hooks'
reject ../hooks
cp .config/git/hooks/pre-commit .config/git/hooks/pre-push
reject .config/git/hooks
rm .config/git/hooks/pre-push
git config --local core.hooksPath personal
reject .config/git/hooks
test "$(git config --local --get core.hooksPath)" = personal
git config --local --unset core.hooksPath
cp .config/git/hooks/pre-commit .git/hooks/commit-msg
reject .config/git/hooks
rm .git/hooks/commit-msg
mv .config/git/hooks .config/git/other
activate .config/git/hooks
test "$(git rev-parse --git-path hooks)" = .git/hooks
echo 'Git hook checks passed'
