# Check registration without building a toolchain or touching live caches.
let
  my = builtins.getFlake (toString ./..);
  actions = enable: (my.inputs.fp.lib.evalFlakeModule {
    inputs.self.outPath = ../.;
    inputs.self.inputs.nixpkgs = my.inputs.nixpkgs;
  } {
    imports = builtins.attrValues my.flakeModuleGroups.essentials ++ [ my.flakeModules.rust ];
    systems = [ "aarch64-darwin" "x86_64-linux" ];
    perSystem.rust.kache.enable = enable;
  }).config.allSystems;
  check = system:
    let
      enabled = (actions true).${system}.myDevShell.cleanups;
      disabled = (actions false).${system}.myDevShell.cleanups;
    in
    assert enabled.cargo.sharedCache == "cargo";
    assert enabled.kache.sharedCache == "kache";
    assert my.inputs.nixpkgs.lib.hasInfix "$HOME/.cache/kache" enabled.kache.script;
    assert my.inputs.nixpkgs.lib.hasInfix "$HOME/Library/Caches/kache" enabled.kache.script
      == (system == "aarch64-darwin");
    assert my.inputs.nixpkgs.lib.hasInfix "/bin/cargo clean gc -Zgc" disabled.cargo.script;
    assert !(disabled ? kache);
    true;
in
builtins.all check [ "aarch64-darwin" "x86_64-linux" ]
