{ l, inputs, ... }:
let
  tests.flatMapPkgs = {
    simple = {
      input = { x = 1; y = 2; };
      expected = { x = 1; y = 2; };
    };
    nested = {
      input = { a = { b = 1; }; };
      expected = { "a.b" = 1; };
    };
    deep = {
      input = { x = { y = { z = 42; }; }; };
      expected = { "x.y.z" = 42; };
    };
  };

  runTest = name: t:
    let res = l.flatMapPkgs t.input;
    in assert res == t.expected ||
      builtins.trace "FAIL: ${name}" false;
    builtins.trace "PASS: ${name}" res;
  allTests = builtins.mapAttrs runTest tests.flatMapPkgs;


in
{
  # TODO also wire the flatMapPkgs tests above into flake.checks.
  perSystem = { pkgs, l, system, ... }: {
    checks.module-graph = pkgs.writeText "module-graph-tests.json" (builtins.toJSON
      (import ../tests/module-graph.nix { my = inputs.self; inherit system; }));
    checks.bash-debug = pkgs.runCommand "bash-debug-tests" { } ''
      ${pkgs.bash}/bin/bash ${../tests/bash-debug.sh} ${pkgs.writeText "bash-debug-fragment" l.sh_use_dbg}
      touch "$out"
    '';
    checks.agents-md-sync = pkgs.runCommand "agents-md-sync-tests" { } ''
      ${pkgs.python3}/bin/python3 ${../tests/sync-agents-md.py}
      touch "$out"
    '';
    checks.bash-fragments =
      let
        results = import ../tests/bash-fragments.nix {
          inherit (pkgs) lib;
          flake-parts = inputs.fp;
        };
      in
      pkgs.runCommand "bash-fragments-tests" {
        results = builtins.toJSON results;
      } ''
        printf '%s\n' "$results"
        touch "$out"
      '';
  };
}
