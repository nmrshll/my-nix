let
  xcode = flake: {
    perSystem = { config, lib, pkgs, system, ... }:
      let
        cfg = config.xcode;
        package = pkgs.own.xcode-metal;
        pins = pkgs.callPackage ../pkgs/xcode-metal/pins.nix {
          inherit (cfg) version metalVersion metalHash metalBuild;
        };
        # Build this app independently of both requireFile inputs. Only the
        # expected path strings cross the bootstrap boundary.
        expected = drv: builtins.unsafeDiscardStringContext (toString drv);
        client = if lib.versionAtLeast pkgs.xcodes.version "2.1" then pkgs.xcodes
          else flake.config.flakeInputsOf.my-nix.nixpkgs-unstable.legacyPackages.${system}.xcodes;
        provision = pkgs.writeShellScriptBin "provision-xcode" ''
          exec ${pkgs.python3}/bin/python3 -I ${../pkgs/xcode-metal/provision.py} \
            ${lib.escapeShellArgs [
              cfg.version cfg.metalVersion (expected pins.xcode)
              (if pins.metal == null then "" else expected pins.metal)
              (if pins.build == null then "" else pins.build)
              "${client}/bin/xcodes"
            ]} "$@"
        '';
        versionType = lib.types.strMatching "[0-9]+(\\.[0-9]+)*";
      in {
        options.xcode = {
          enable = lib.mkEnableOption "project-specific Xcode and Metal tools on Apple silicon";
          version = lib.mkOption { type = versionType; description = "Exact Xcode release in nixpkgs."; };
          metalVersion = lib.mkOption { type = versionType; description = "Metal MobileAsset version."; };
          metalBuild = lib.mkOption {
            type = lib.types.nullOr (lib.types.strMatching "[a-zA-Z0-9]+");
            default = null;
            description = "Optional Apple build ID for xcodebuild -downloadComponent.";
          };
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
            inherit pins;
            inherit (cfg) version metalVersion env;
          };
          apps.provision-xcode = {
            type = "app";
            program = "${provision}/bin/provision-xcode";
          };
          myDevShell.preShellHooks.xcode = ''
            if [[ -n "''${myNixDir:-}" ]]; then
              watch_file "$myNixDir/modules/xcode.nix"
              for file in "$myNixDir/pkgs/xcode-metal/"*; do
                watch_file "$file"
              done
            fi
            if declare -F nix_direnv_disallow_fallback >/dev/null; then
              nix_direnv_disallow_fallback
            fi
            nix run "$@" .#provision-xcode -- --non-interactive >&2 || return 1
          '';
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
  flake.templates.xcode-direnv = {
    path = ../templates/xcode-direnv;
    description = "Provision pinned Apple tools before loading a my-nix dev shell";
  };
  flake.flakeModules = { inherit xcode; };
  imports = [ xcode ];
}
