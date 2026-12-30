{ lib }:
let
  inherit (lib) mkOption types;
  strings = mkOption {
    type = types.listOf types.str;
    default = [ ];
  };
  formats = s: lib.filter (x: x != "") (lib.splitString " " s);
in
{
  flake.flakeModules = {
    asset-storage =
      { config, ... }:
      let
        policy = config.assetStorage;
      in
      {
        options.assetStorage = {
          codeFilter = mkOption {
            type = types.strMatching "[a-zA-Z0-9_-]+";
            default = "repo-code";
          };
          remote = mkOption {
            type = types.strMatching "[a-zA-Z0-9_][a-zA-Z0-9_.-]*";
            default = "hf";
          };
          maxCodeBytes = mkOption {
            type = types.ints.positive;
            default = 2097152;
          };
          lfs.paths = strings;
          lfs.extensions = mkOption {
            type = types.listOf (types.strMatching "[a-z0-9]+");
            apply = xs: lib.sort builtins.lessThan (lib.unique xs);
            default = [ ];
          };
          codeExceptions = strings;
          forbidden.paths = strings;
          forbidden.sha256 = mkOption {
            type = types.listOf (types.strMatching "[0-9a-f]{64}");
            default = [ ];
          };
          reservedCodeDirs = strings;
          reservedCodePaths = strings;
        };
        config = {
          assetStorage.lfs.extensions = formats "png jpg jpeg webp gif bmp tga tif tiff exr hdr ico wav ogg mp3 flac mp4 webm mov ttf otf woff woff2 exe dll pdb so dylib a lib bin zip 7z rar tar gz xz zst pdf doc docx pptx xlsx";
          perSystem =
            { pkgs, config, ... }:
            let
              tools = [
                pkgs.git
                pkgs.git-lfs
                pkgs.git-xet
                pkgs.python3
              ];
              settings = pkgs.writeText "asset-storage.json" (builtins.toJSON policy);
              driver = pkgs.writeShellScript "asset-storage" ''
                export PATH="${lib.makeBinPath tools}:$PATH"
                exec ${pkgs.python3}/bin/python3 ${./storage.py} ${settings} "$@"
              '';
              commands = {
                setup-repository = config.myDevShell.scripts.setup-git-hooks;
                check-storage = ''exec ${driver} check "$@"'';
                storage-sync = ''exec ${driver} sync "$@"'';
                storage-history = ''exec ${driver} history "$@"'';
                assets-fetch = ''exec ${driver} fetch "$@"'';
                assets-check = ''exec ${driver} verify "$@"'';
              };
              script = name: body: ''
                set -eu
                export PATH="${lib.makeBinPath tools}:$PATH"
                cd "$(git rev-parse --show-toplevel)"
                ${body}
              '';
              programs = builtins.mapAttrs script commands;
            in
            {
              myDevShell.buildInputs = tools;
              myDevShell.scripts = programs;
              apps = lib.mapAttrs (name: body: {
                type = "app";
                program = "${pkgs.writeShellScriptBin name body}/bin/${name}";
              }) programs;
              myDevShell.git = {
                lfs.enable = true;
                afterInstall = "${driver} setup";
                hooks.pre-commit.storage = {
                  order = 100;
                  script = "exec ${driver} check";
                };
                hooks.pre-push.storage = {
                  order = 100;
                  script = "exec ${driver} push";
                };
                hooks.pre-push.lfs.runtimeInputs = [ pkgs.git-xet ];
              };
            };
        };
      };
    game = {
      assetStorage.lfs.extensions = formats "dds ktx ktx2 texture bank spv snapshot pk3 bsp aas qvm roq";
    };
    threeD.assetStorage.lfs.extensions = formats "glb gltf obj fbx mesh cube";
    blender.assetStorage.lfs.extensions = [ "blend" ];
    unreal.assetStorage = {
      lfs.extensions = [
        "uasset"
        "umap"
      ];
      forbidden.paths = [
        "/DerivedDataCache/**"
        "/Intermediate/**"
        "/Saved/**"
      ];
    };
    game-threeD = { };
  };
}
