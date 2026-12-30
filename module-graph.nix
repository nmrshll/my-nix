# Resolve imports before module evaluation. All public names and group aliases
# refer to the same keyed wrappers, including when my-nix consumes them itself.
{ inputs, lib }:
let
  helpers = (import ./utils/lib.p.nix { inherit lib; }).extraLib;

  # Each module lists its direct prerequisites. Groups are convenience aliases.
  requires = {
    pkgsArg = [ "extraLib" ];
    myLib = [ "pkgsArg" ];
    moduleTypes = [ "extraLib" ];
    exposePkgs = [ "myLib" ];
    darwinPkgsLib = [ "myLib" ];
    ownPkgsBase = [ "exposePkgs" ];
    devShell = [ "myLib" ];
    ai-skills = [ "devShell" ];
    ui = [ "ai-skills" ];
    frontend = [ "ui" "ownPkgs_aiAgents" ];
    artifact-design = [ "ai-skills" ];
    asset-storage = [ "git" "git-xet" "devShell" ];
    game = [ "asset-storage" ];
    threeD = [ "asset-storage" ];
    blender = [ "threeD" ];
    unreal = [ "threeD" ];
    game-threeD = [ "game" "threeD" ];
    git-xet = [ "ai-skills" ];
    git = [ "ai-skills" "bash" "exposePkgs" ];
    zmux = [ "myLib" ];
    cli-tools = [ "devShell" "exposePkgs" "bash" "bin" "zmux" ];
    web = [ "ai-skills" "ownPkgs_aiAgents" "bash" "zmux" ];
    rust = [ "ai-skills" "ownPkgs_programming" "rustOverlay" "bash" "bin" "editorSettings" ];
    solana = [ "ai-skills" "rustOverlay" ];
    rustOverlay = [ "myLib" "exposeInputs" ];
    xcode = [ "devShell" "ownPkgsBase" "exposeInputs" ];
    referenceDocs = [ "devShell" "exposePkgs" ];
    python = [ "devShell" ];
    noir = [ "devShell" "exposePkgs" "bash" "bin" "editorSettings" ];
    nix = [ "devShell" "exposePkgs" "bin" ];
    editors = [ "devShell" "exposePkgs" "bash" "bin" "editorSettings" ];
    services = [ "exposePkgs" "bash" "bin" ];
    luluPolicy = [ "ownPkgsBase" ];
    mediaCurfew = [ "ownPkgsBase" ];
    ownPkgs2 = map (group: "ownPkgs_${group}") [
      "aiProviders" "aiAgents" "cli" "editors" "gui" "genAi" "libs" "services"
    ];
  };

  dependencies = name:
    if lib.hasPrefix "ownPkgs_" name then
      [ "ownPkgsBase" ] ++ lib.optional
        (builtins.elem name [ "ownPkgs_aiProviders" "ownPkgs_editors" "ownPkgs_gui" ]) "darwinPkgsLib"
    else requires.${name} or [ ];

  # Load declarations without consulting the consumer's config or module args.
  files = builtins.partition (lib.hasSuffix ".tests.p.nix")
    (helpers.findNixFilesRec ./modules ++ helpers.findNixFilesRec ./utils);
  read = file:
    let part = import file;
    in (if builtins.isFunction part then part { inherit lib; } else part).flake;
  parts = map read files.wrong;
  collect = select: lib.foldl' (acc: part:
    let
      additions = select part;
      duplicates = builtins.attrNames (builtins.intersectAttrs acc additions);
    in if duplicates == [ ] then acc // additions
       else throw "Duplicate my-nix modules: ${lib.concatStringsSep ", " duplicates}"
  ) { } parts;

  public = collect (part: part.flakeModules or { });
  group = name: collect (part: part.flakeModuleGroups.${name} or { });
  essentials = group "essentials";
  definitions = (group "utils") // essentials // public // {
    exposeInputs.options.flakeInputsOf.my-nix = helpers.constOpt inputs;
    rustOverlay = { config, ... }: {
      perSystem.pkgs.overlays = [ (import config.flakeInputsOf.my-nix.rust-overlay) ];
    };
  };

  # Fail before Nix recursively collects imports, with the offending path.
  check = path: name:
    let trace = lib.concatStringsSep " -> " (path ++ [ name ]);
    in if !(builtins.hasAttr name definitions) then throw "Unknown my-nix module: ${trace}"
       else if builtins.elem name path then throw "Circular my-nix dependency: ${trace}"
       else builtins.all (check (path ++ [ name ])) (dependencies name);

  moduleKey = name: builtins.unsafeDiscardStringContext "${toString ./.}#${name}";
  modules = lib.mapAttrs (name: body: {
    key = moduleKey name;
    imports = map (dep: modules.${dep}) (dependencies name) ++ [ body ];
  }) definitions;
  # These entry points are for consumers only. Importing every specialization
  # in the publishing flake would turn on all framework options by default.
  namespace = parent: features: {
    default = modules.${parent};
  } // lib.genAttrs features (feature: {
    key = moduleKey "${parent}.${feature}";
    imports = [ modules.${parent} ];
    config.${parent}.${feature}.enable = lib.mkDefault true;
  });
  storageModules = [ "asset-storage" "game" "threeD" "blender" "unreal" "game-threeD" ];
  select = names: builtins.intersectAttrs names modules;
  withInputs = names: select names // { inherit (modules) exposeInputs; };
  groups = {
    essentials = withInputs essentials;
    utils = withInputs (group "utils");
  };
in
assert builtins.all (check [ ]) (builtins.attrNames (definitions // requires));
{
  modules = removeAttrs (select public) ([ "frontend" "artifact-design" ] ++ storageModules) // {
    asset-storage.default = modules.asset-storage;
    game = {
      default = modules.game;
      threeD = modules.game-threeD;
    };
    threeD = {
      default = modules.threeD;
      inherit (modules) blender unreal;
      game = modules.game-threeD;
    };
    web = namespace "web" [ "astro" "solidjs" "react" "playwright" ];
    rust = namespace "rust" [ "gpui" ];
    ui = {
      default = modules.ui;
      inherit (modules) frontend artifact-design;
    };
  };
  flakeModules = select public // { essentials = groups.essentials; };
  flakeModuleGroups = groups;
  templates = collect (part: part.templates or { });
  # Test modules only run in the publishing flake.
  # The publishing checkout is not itself an asset repository.
  imports = builtins.attrValues (removeAttrs modules storageModules) ++ files.right;
}
