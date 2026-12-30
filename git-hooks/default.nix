# Standalone perSystem module. The dev shell prepends git.activation to its shellHook.
{ lib, pkgs, config, ... }:
let
  inherit (lib) types mkOption;
  cfg = config.myDevShell.git;
  action = types.submodule {
    options = {
      enable = mkOption { type = types.bool; default = true; };
      order = mkOption { type = types.int; default = 500; };
      script = mkOption { type = types.str; };
      runtimeInputs = mkOption { type = types.listOf types.package; default = []; };
      failOnError = mkOption { type = types.bool; default = true; };
    };
  };

  # attrNames is lexical and sort is stable, so ties are deterministic.
  ordered = lib.mapAttrs (_: actions:
    lib.sort (a: b: a.order < b.order)
      (lib.mapAttrsToList (name: value: value // { inherit name; })
        (lib.filterAttrs (_: a: a.enable) actions))
  ) cfg.hooks;
  events = lib.filterAttrs (_: actions: actions != []) ordered;
  validName = name: builtins.match "[a-zA-Z0-9][a-zA-Z0-9._-]*" name != null;

  runAction = event: replay: a:
    assert lib.assertMsg (validName a.name) "Invalid action name for Git hook ${event}";
    let
      program = pkgs.writeShellScript "git-${event}-${a.name}" ''
        set -euo pipefail
        ${lib.optionalString (a.runtimeInputs != []) ''export PATH="${lib.makeBinPath a.runtimeInputs}:$PATH"''}
        ${a.script}
      '';
    in ''
      ${program} "$@" ${lib.optionalString replay ''< "$records"''} || {
        status=$?
        echo "Git hook ${event}/${a.name} failed ($status)" >&2
        ${lib.optionalString a.failOnError ''exit "$status"''}
      }
    '';

  runner = event: actions:
    assert lib.assertMsg (validName event) "Invalid Git hook event: ${event}";
    let
      # Only consume stdin for events where Git supplies a record stream.
      replay = builtins.length actions > 1 && builtins.elem event [
        "pre-push" "pre-receive" "post-receive" "post-rewrite" "reference-transaction"
      ];
    in pkgs.writeShellScript "git-${event}" ''
      set -euo pipefail
      ${lib.optionalString replay ''
        records=$(${pkgs.coreutils}/bin/mktemp)
        trap '${pkgs.coreutils}/bin/rm -f "$records"' EXIT
        ${pkgs.coreutils}/bin/cat > "$records"
      ''}
      ${lib.concatMapStringsSep "\n" (runAction event replay) actions}
      exit 0
    '';
  bundle = pkgs.linkFarm "my-nix-git-hooks" (lib.mapAttrsToList (event: actions: {
    name = event;
    path = runner event actions;
  }) events);

  lfsEvents = [ "pre-push" "post-checkout" "post-commit" "post-merge" ];
  managesLfs = event: cfg.lfs.enable && (cfg.hooks.${event}.lfs.enable or false);
  lfsArgs = lib.concatMapStringsSep " " (event: "--lfs ${event}") (builtins.filter managesLfs lfsEvents);
  install = pkgs.writeShellScript "setup-git-hooks" ''
    set -eu
    export PATH="${lib.makeBinPath ([ pkgs.git ] ++ lib.optional cfg.lfs.enable pkgs.git-lfs)}:$PATH"
    ${pkgs.python3}/bin/python3 ${./install.py} ${bundle} ${lfsArgs}
    ${cfg.afterInstall}
  '';
in {
  options.myDevShell.git = {
    hooks = mkOption {
      type = types.attrsOf (types.attrsOf action);
      default = {};
      description = "Named actions by Git event. Lower order runs first, then lexical action name.";
    };
    lfs.enable = lib.mkEnableOption "Git LFS upload and checkout actions";
    afterInstall = mkOption {
      type = types.lines;
      default = "";
      description = "Checkout setup after successful installation of managed hooks.";
    };
    activation = mkOption {
      type = types.lines;
      readOnly = true;
      internal = true;
      description = "Native hook activation, independent of named shell hook overrides.";
    };
  };
  config = {
    myDevShell.git.hooks = lib.mkIf cfg.lfs.enable (lib.genAttrs lfsEvents (event: {
      lfs = {
        order = lib.mkDefault 1000;
        runtimeInputs = [ pkgs.git pkgs.git-lfs ];
        script = ''exec git lfs ${event} "$@"'';
      };
    }));
    myDevShell.git.activation = lib.optionalString (cfg.hooks != {}) ''
      if [ -e .git ]; then
        ${install} || exit 1
      fi
    '';
    myDevShell.scripts = lib.optionalAttrs (cfg.hooks != {}) {
      setup-git-hooks = ''exec ${install}'';
    };
  };
}
