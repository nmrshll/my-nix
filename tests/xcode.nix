# nix build --impure --no-link --file tests/xcode.nix package scoped full
let
  my = builtins.getFlake (toString ./..);
  eval = system: toolchain: settings:
    (my.inputs.fp.lib.evalFlakeModule {
      inputs.self.outPath = ../.;
      inputs.self.inputs.nixpkgs = my.inputs.nixpkgs;
    } {
      systems = [ system ];
      imports = builtins.attrValues my.flakeModuleGroups.essentials ++ [ my.flakeModules.xcode ];
      perSystem = { lib, ... }: {
        # The fixture must not edit the checkout or start editor integrations.
        myDevShell.shellHooks = {
          ai-skills = lib.mkForce "";
          configure-editors = lib.mkForce "";
          configure-zed = lib.mkForce "";
        };
        xcode = settings;
        myDevShell.toolchain = toolchain;
      };
    }).config.allSystems.${system};
  settings = {
    enable = true;
    version = "26.1";
    metalVersion = "17.2.54.0";
    env.XCODE_TEST = "test value";
  };
  apple = eval "aarch64-darwin";
  scoped = apple "nixpkgs" settings;
  full = apple "xcode" settings;
  package = (scoped.ownPkgs.xcode-metal {});
in
assert !((apple "nixpkgs" {}).ownPkgs ? xcode-metal);
assert !((eval "x86_64-linux" "nixpkgs" settings).ownPkgs ? xcode-metal);
assert !(builtins.tryEval (apple "nixpkgs" (settings // { metalVersion = "99"; })).myDevShell.shellHooks.xcode).success;
assert !(scoped.myDevShell.shellHooks ? toolchain);
assert builtins.match ".*xcode-env.*" full.myDevShell.shellHooks.toolchain != null;
{
  inherit package;
  scoped = scoped.devShells.default;
  full = full.devShells.default;
}
