with builtins; let

  # Let any module add overlays or extra packages / pkgs.lib.X to the pkgs perSystem arg.
  flakeModules.pkgsArg = { self, ... }: {
    perSystem = { config, lib, system, ... }:
      let
        l = lib // (import ./lib.p.nix { inherit lib; }).extraLib;
        overlayType = l.mkOptionType { name = "nixpkgs-overlay"; description = "nixpkgs overlay"; check = l.isFunction; merge = l.mergeOneOption; };
      in {
        options.pkgs.extraPkgs = l.mkOption { type = l.types.nestedAttrs l.types.package; default = { }; };
        options.pkgs.overlays = l.mkOption { type = l.types.listOf overlayType; default = [ ]; };
        options.pkgs.nixpkgsConfig = l.mkOption { type = l.types.unspecified; default = { }; };
        # let any module add to pkgs.lib.X perSystem arg
        options.pkgs.extraLib = l.mkOption { type = l.types.nestedAttrs l.types.unspecified; default = { }; };
        options.pkgs.extraBin = l.mkOption { type = l.types.nestedAttrs l.types.str; default = { }; };

        config.pkgs.overlays = [
          (final: prev: { lib = l.deepMergeSetList [ (prev.lib or { }) config.pkgs.extraLib ]; })
          (final: prev: { bin = l.deepMergeSetList [ (prev.bin or { }) config.pkgs.extraBin ]; })
          (final: prev: { extraPkgs = l.deepMergeSetList [ (prev.extraPkgs or { }) config.pkgs.extraPkgs ]; })
        ]; /* TODO: here we could cycle through extraPkgs and gen 1 overlay per key */

        config.pkgs.nixpkgsConfig.allowUnfree = true;
        # config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [ "terraform" ];

        # inject into perSystem pkgs
        config._module.args.pkgs = import self.inputs.nixpkgs {
          inherit system;
          overlays = config.pkgs.overlays;
          config = config.pkgs.nixpkgsConfig;
        };
      };
  };

  # # WHY: if a flakeModule adds to "packages" output directly, then consumers of the module will also get "packages" polluted.
  # # This module lets flakeModules add packages to expose as outputs of this flake, but not consumer flakes.
  # TODO local/exposed version of all outputs
  flakeModules.exposePkgs = { ... }: {
    config.perSystem = { l, ... }: {
      options.expose.packages = l.mkOption { type = l.types.nestedAttrs l.types.package; default = { }; };
    };
  };

  flakeModules.bin = { lib, flake-parts-lib, ... }: flake-parts-lib.mkTransposedPerSystemModule {
    name = "bin";
    option = lib.mkOption { type = lib.types.lazyAttrsOf lib.types.str; /* default = { }; */ };
    file = ./util-options.nix;
  };
  # flakeModules.perSystemLib = { lib, flake-parts-lib, ... }: flake-parts-lib.mkTransposedPerSystemModule {
  #   name = "lib";
  #   option = lib.mkOption { type = lib.types.lazyAttrsOf lib.types.unspecified; /* default = { }; */ };
  #   file = ./util-options.nix;
  # };
  # flakeModules.bin = { lib, ... }: {
  #   perSystem = { ... }: {
  #     options.bin = lib.mkOption { type = lib.types.attrsOf lib.types.str; default = { }; };
  #     # config.bin = config.bin;
  #   };
  # };

  # NOTE: flakeModules.ownPkgs (the pkgDefs-based collector) is removed.
  # Packages are now defined directly in pkgs/*.nix as perSystem.ownPkgs.<name>,
  # one `ownPkgs.X = let ...; in mkPkg { };` per package, and exposed by
  # flakeModules.ownPkgs2 below. To pin/build a specific version of a package,
  # use the passthru attrs `versions` and `mkPkg` (and `src` when the package
  # is built from a single download).
  #
  # WHY lazy: each `ownPkgs.X` value is a nullary function (`{}: mkPkg { }`),
  # never a package. The module system WHNF-forces every definition of a merged
  # option (to check `isAttrs d.value`), so storing packages directly would
  # evaluate ALL of them as soon as ANY downstream flake reads ANY `ownPkgs`
  # entry (e.g. `pkgs.own.oxmgr` in a devshell pulls in `hermes-agent`'s
  # `builtins.getFlake`, which fails on a cold store). Functions are already in
  # WHNF, so merging/inspecting the set is free; the body only runs when some
  # consumer actually demands that package. Downstream flakes therefore never
  # need to null out entries they don't use.
  # Per-platform `null` entries are kept as null under `pkgs.own.<name>`; they
  # are dropped from `expose.packages.own`. Plain (non-function) values still
  # work without wrapping them in a function.

  flakeModules.ownPkgsBase = { ... }: {
    config.perSystem = perSys@{ l, ... }:
      let
        packages = builtins.mapAttrs (_: v: if builtins.isFunction v then v { } else v)
          perSys.config.ownPkgs;
      in {
        options.ownPkgs = l.mkOption { type = l.types.attrsOf l.types.unspecified; default = { }; };
        config.pkgs.overlays = [
          (final: prev: { own = (prev.own or { }) // packages; })
        ];
        # NOTE: the publish-all path; intentionally eager (forces every entry).
        config.expose.packages.own = l.filterAttrs (_: v: v != null) packages;
      };
  };



  flakeModules.ownPkgs_aiProviders = { ... }: { imports = [ ../pkgs/ai-providers.nix ]; };
  flakeModules.ownPkgs_aiAgents = { ... }: { imports = [ ../pkgs/ai-agents.nix ]; };
  flakeModules.ownPkgs_cli = { ... }: { imports = [ ../pkgs/cli-pkgs.nix ]; };
  flakeModules.ownPkgs_editors = { ... }: { imports = [ ../pkgs/editor-pkgs.nix ]; };
  flakeModules.ownPkgs_gui = { ... }: { imports = [ ../pkgs/gui-pkgs.nix ]; };
  flakeModules.ownPkgs_games = { ... }: { imports = [ ../pkgs/games.nix ]; };
  flakeModules.ownPkgs_genAi = { ... }: { imports = [ ../pkgs/gen-ai.nix ]; };
  flakeModules.ownPkgs_programming = { ... }: { imports = [ ../pkgs/programming.nix ]; };
  flakeModules.ownPkgs_browsers = { ... }: { imports = [ ../pkgs/browsers.nix ]; };
  flakeModules.ownPkgs_libs = { ... }: { imports = [ ../pkgs/libs-pkgs.nix ]; };
  flakeModules.ownPkgs_services = { ... }: { imports = [ ../pkgs/service-pkgs.nix ]; };

  # The graph supplies the imports of this compatibility bundle.
  flakeModules.ownPkgs2 = { };

  # let any module extend the flakeModule/perSystem lib arg
  flakeModules.extraLib = { config, lib, /*flake-parts-lib, inputs,*/ ... }: {
    # imports = [
    #   # TODO does this let other modules set flake.lib.${system} ??
    #   (flake-parts-lib.mkTransposedPerSystemModule {
    #     name = "lib";
    #     option = lib.mkOption { type = lib.types.lazyAttrsOf lib.types.unspecified; default = { }; };
    #     file = ./util-options.nix;
    #   })
    # ];


    # TODO nestedAttrs
    options.extraLib = lib.mkOption {
      type = lib.types.anything // {
        merge = loc: defs:
          let
            values = lib.getValues defs;
            baseLib = (import ./lib.p.nix { inherit lib; }).extraLib;
          in
          baseLib.deepMergeSetList ([ lib ] ++ values);
      };
      default = { };
    };
    config = {
      # TODO find a way to merge with global libs, preferably with a namespace
      # Use the merged option value directly to avoid manual merging logic here
      _module.args.l = config.extraLib;
    };

    # TODO expose extraLib in flake outputs under lib
    # options.flake.lib = lib.mkOption { type = lib.types.lazyAttrsOf lib.types.str; default = { }; };
    # lib = config.lib;

    config.perSystem = { config, lib, ... }: {
      # _module.args.lib = lib // config.lib;
      options.extraLib = lib.mkOption {
        type = lib.types.anything // {
          merge = loc: defs:
            let
              values = lib.getValues defs;
              baseLib = (import ./lib.p.nix { inherit lib; }).extraLib;
            in
            baseLib.deepMergeSetList ([ lib ] ++ values);
        };
        default = { };
      };
      config = {
        _module.args.l = config.extraLib;
      };
      # config.bin = config.bin;
    };
  };

  flakeModules.moduleTypes = { l, ... }: {
    options.flakeModules = l.mkOption { type = l.types.lazyAttrsOf l.types.unspecified; default = { }; };
    options.flake.flakeModules = l.mkOption { type = l.types.lazyAttrsOf l.types.unspecified; default = { }; };
    options.flake.flakeModuleGroups = l.mkOption { type = l.types.lazyAttrsOf l.types.unspecified; default = { }; };
    # config.flake.flakeModules = (l.deepMergeSetList [
    #   config.flakeModules
    #   # { utils.all.imports = attrValues config.flakeModules.utils; }
    # ]);
  };

in
{
  flake.flakeModules = flakeModules;
  flake.flakeModuleGroups = {
    utils = removeAttrs flakeModules [ "ownPkgs2" ];
    essentials = removeAttrs flakeModules [ "ownPkgs2" ];
  };
}
