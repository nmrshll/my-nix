{ lib }:
let
  inherit (lib) mkOption types;
  strings = mkOption {
    type = types.listOf types.str;
    default = [ ];
  };
  common = formats "png jpg jpeg webp gif bmp tga tif tiff exr hdr ico wav ogg mp3 flac mp4 webm mov ttf otf woff woff2 exe dll pdb so dylib a lib bin zip 7z rar tar gz xz zst pdf doc docx pptx xlsx";
  game = formats "dds ktx ktx2 texture bank spv snapshot pk3 bsp aas qvm roq";
  # Reserve known payloads in code even when a project routes LFS by path only.
  guard = extensions: map (ext: "*.${ext}") extensions;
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
          versionedAttributes = mkOption {
            description = "Use each tree's own Git attributes instead of generating routing rules.";
            default = null;
            type = types.nullOr (types.submodule {
              options.legacyThrough = mkOption {
                description = "Last commit whose ancestors may lack the ordinary code filter.";
                type = types.nullOr (types.strMatching "[0-9a-f]{40}([0-9a-f]{24})?");
                default = null;
              };
            });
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
          reservedCodePaths = mkOption {
            type = types.listOf types.str;
            apply = xs: lib.sort builtins.lessThan (lib.unique xs);
            default = [ ];
          };
        };
        config = {
          assetStorage.lfs.extensions = common;
          assetStorage.reservedCodePaths = guard common;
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
              implementation = pkgs.runCommand "asset-storage-policy" { } ''
                mkdir -p "$out"
                cp ${./storage.py} "$out/storage_policy.py"
                cp ${settings} "$out/policy.json"
              '';
              driver = pkgs.writeShellScript "asset-storage" ''
                export PATH="${lib.makeBinPath tools}:$PATH"
                exec ${pkgs.python3}/bin/python3 ${implementation}/storage_policy.py "$@"
              '';
              commands = {
                setup-repository = config.myDevShell.scripts.setup-git-hooks;
                check-storage = ''exec ${driver} check "$@"'';
                storage-history = ''exec ${driver} history "$@"'';
                assets-fetch = ''exec ${driver} fetch "$@"'';
                assets-check = ''exec ${driver} verify "$@"'';
              } // lib.optionalAttrs (policy.versionedAttributes == null) {
                storage-sync = ''exec ${driver} sync "$@"'';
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
              myDevShell.env.ASSET_STORAGE_POLICY = "${implementation}";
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
      assetStorage.lfs.extensions = game;
      assetStorage.reservedCodePaths = guard (game ++ formats "arena ase blend bot crosshair cube dat fbx glb gltf icns iqm map md3 md4 md5anim md5mesh mdc mds mesh obj prt rad shader skin srf svg voice");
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
