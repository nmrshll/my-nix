let
  xcode = { ... }: {
    perSystem = { config, lib, pkgs, system, ... }:
      let
        cfg = config.xcode;
        package = pkgs.own.xcode-metal;
        versionType = lib.types.strMatching "[0-9]+(\\.[0-9]+)*";
      in {
        options.xcode = {
          enable = lib.mkEnableOption "project-specific Xcode and Metal tools on Apple silicon";
          version = lib.mkOption { type = versionType; description = "Exact Xcode release in nixpkgs."; };
          metalVersion = lib.mkOption { type = versionType; description = "Metal MobileAsset version."; };
          metalHash = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Recursive Metal.xctoolchain SHA-256 for a new version pair.";
          };
          env = lib.mkOption {
            type = lib.types.addCheck (lib.types.attrsOf lib.types.str)
              (vars: lib.all (name: builtins.match "[A-Za-z_][A-Za-z0-9_]*" name != null) (builtins.attrNames vars));
            default = { };
            description = "Extra or overridden variables for the Apple tool environment.";
          };
        };
        config = lib.mkIf (cfg.enable && system == "aarch64-darwin") {
          ownPkgs.xcode-metal = {}: pkgs.callPackage ../pkgs/xcode-metal {
            inherit (cfg) version metalVersion metalHash env;
          };
          myDevShell.buildInputs = [ package ];
          # Replace the system Xcode hook only for a full Apple shell.
          # Keep the nixpkgs compiler and SDK together in mixed projects.
          myDevShell.shellHooks = lib.mkMerge [
            { xcode = ''export PATH="${package}/bin:$PATH"''; }
            (lib.mkIf (config.myDevShell.toolchain == "xcode") {
              toolchain = lib.mkForce ''source ${package.setup}'';
            })
          ];
        };
      };
  };
in {
  flake.flakeModules = { inherit xcode; };
  imports = [ xcode ];
}
