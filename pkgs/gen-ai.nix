{ inputs, ... }: {
  config.perSystem = { pkgs, l, lib, system, inputs', ... }:
    let
      herdr = import ./gen-ai/herdr.nix { inherit pkgs; };
      unstable = import inputs.nixpkgs-unstable { inherit system; config = pkgs.config; };
    in {
      # The pinned nixpkgs releases predate LM Studio 0.4.28.
      ownPkgs.lmstudio = {}:
        if system != "aarch64-darwin" then null else
        pkgs.callPackage ./gen-ai/lmstudio.nix { };
      ownPkgs.antigravity-cli = {}:
        if system != "aarch64-darwin" then null else
        pkgs.callPackage ./gen-ai/antigravity-cli.nix {
          upstream = unstable.antigravity-cli;
        };
      ownPkgs.antigravity-app = {}:
        if system != "aarch64-darwin" then null else
        pkgs.callPackage ./gen-ai/antigravity-app.nix {
          upstream = unstable.antigravity-hub;
        };
      ownPkgs.herdr-app = {}:
        if system != "aarch64-darwin" then null else herdr.herdr-app;
      ownPkgs.herdr-core = {}:
        if system != "aarch64-darwin" then null else herdr.herdr-core;
      ownPkgs.herdr-paddock = {}: herdr.herdr-paddock;

      ownPkgs.comfy-ui = {}:
        if system != "aarch64-darwin" then null else
        pkgs.callPackage ./gen-ai/comfy-ui.nix {
          comfyui = pkgs.callPackage ./gen-ai/comfy-ui/backend.nix {
            upstream = inputs'.nixpkgs-unstable.legacyPackages.comfyui;
          };
        };
      ownPkgs.comfy-ui-model-downloader = {}:
        pkgs.callPackage ./gen-ai/comfy-ui/downloader.nix { };

      ownPkgs.monocode = {}:
        if system != "aarch64-darwin" then null
        else pkgs.callPackage ./gen-ai/monocode.nix { };
      # nixpkgs' orca is the GNOME screen reader.
      ownPkgs.orca = {}:
        if system != "aarch64-darwin" then null
        else pkgs.callPackage ./gen-ai/orca.nix { };
      # nixpkgs' bb is the AAlib demo.
      ownPkgs.bb-desktop = {}:
        if system != "aarch64-darwin" then null
        else pkgs.callPackage ./gen-ai/bb-desktop.nix { };
      ownPkgs.pi-coding-agent = {}:
        import ./gen-ai/pi-coding-agent.nix { inherit pkgs l lib system; };
      ownPkgs.zed-delta = {}:
        if system != "aarch64-darwin" then null
        else pkgs.callPackage ./gen-ai/zed-delta.nix { };
    };
}
