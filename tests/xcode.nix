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
  package = scoped.ownPkgs.xcode-metal {};
  unknown = apple "nixpkgs" (settings // { metalVersion = "99"; });
in
assert !((apple "nixpkgs" {}).ownPkgs ? xcode-metal);
assert !((eval "x86_64-linux" "nixpkgs" settings).ownPkgs ? xcode-metal);
assert !(builtins.tryEval unknown.myDevShell.shellHooks.xcode).success;
# A new release must be provisionable before its Metal hash is recorded.
assert builtins.isString unknown.apps.provision-xcode.program;
assert !((apple "nixpkgs" {}).apps ? provision-xcode);
assert !((eval "x86_64-linux" "nixpkgs" settings).apps ? provision-xcode);
assert !(scoped.myDevShell.shellHooks ? toolchain);
assert builtins.match ".*xcode-env.*" full.myDevShell.shellHooks.toolchain != null;
{
  inherit package;
  scoped = scoped.devShells.default;
  full = full.devShells.default;
}
