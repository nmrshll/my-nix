# Check Rust shell settings and cleanup registration without building a toolchain or touching live caches.
let
  my = builtins.getFlake (toString ./..);
  shells = kache: (my.inputs.fp.lib.evalFlakeModule {
    inputs.self.outPath = ../.;
    inputs.self.inputs.nixpkgs = my.inputs.nixpkgs;
  } {
    imports = builtins.attrValues my.flakeModuleGroups.essentials ++ [ my.flakeModules.rust ];
    systems = [ "aarch64-darwin" "x86_64-linux" ];
    perSystem.rust.kache = kache;
  }).config.allSystems;
  check = system:
    let
      get = kache: (shells kache).${system}.myDevShell;
      selected = { incrementalCrates = [ "my_app" "my_cli" "my_app" ]; };
      defaults = get { };
      withoutKache = get (selected // { enable = false; });
      enabled = defaults.cleanups;
      disabled = withoutKache.cleanups;
    in
    assert !(defaults.env ? KACHE_INCREMENTAL_CRATES);
    assert !(withoutKache.env ? KACHE_INCREMENTAL_CRATES);
    assert (get selected).env.KACHE_INCREMENTAL_CRATES == "my_app,my_cli";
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
