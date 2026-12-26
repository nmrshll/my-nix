{
  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
  inputs.nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
  inputs.fp.url = "github:hercules-ci/flake-parts";
  inputs.rust-overlay = { url = "github:oxalica/rust-overlay"; inputs.nixpkgs.follows = "nixpkgs"; };
  inputs.crane = { url = "github:ipetkov/crane"; };
  inputs.tools = { url = "git+ssh://git@gitlab.com/nmrshll/tools.git"; inputs.nixpkgs.follows = "nixpkgs"; inputs.parts.follows = "fp"; inputs.my-nix.follows = "/"; };

  nixConfig.experimental-features = [ "flakes" "nix-command" ];
  nixConfig.allow-unsafe-native-code-during-evaluation = true;
  nixConfig.allow-import-from-derivation = true;

  outputs = inputs@{ fp, ... }: fp.lib.mkFlake { inherit inputs; } ({ lib, ... }:
    let
      graph = import ./module-graph.nix { inherit inputs lib; };
    in {
      debug = true;
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" "x86_64-darwin" ];
      inherit (graph) imports;
      flake = { inherit (graph) modules flakeModules flakeModuleGroups templates; };

      perSystem = { config, l, self', ... }: {
        packages = l.flatMapPkgs config.expose.packages;
        # This tells Nix: "To check this flake, try to build all my packages"
        checks = self'.packages;
      };
    });
}
