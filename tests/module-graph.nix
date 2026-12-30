# nix eval --impure --json --expr 'import ./tests/module-graph.nix {}'
{ my ? builtins.getFlake (toString ./..), system ? "aarch64-darwin" }:
let
  inherit (my.inputs.nixpkgs) lib;
  m = my.flakeModules;
  ns = my.modules;
  essentials = builtins.attrValues my.flakeModuleGroups.essentials;
  eval = imports: (my.inputs.fp.lib.evalFlakeModule {
    inputs.self.outPath = ../.;
    inputs.self.inputs.nixpkgs = my.inputs.nixpkgs;
  } {
    inherit imports;
    systems = [ system ];
  }).config;
  per = imports: (eval imports).allSystems.${system};

  # Both parents transitively need the installer, package collector and shell.
  parents = [ { imports = [ m.frontend ]; } { imports = [ m.web ]; } ];
  explicit = with m; [ ai-skills ownPkgsBase ownPkgs_aiAgents devShell web frontend ];
  diamond = per parents;
  repeated = per (parents ++ explicit);
  grouped = per (essentials ++ parents);
  compat = per (essentials ++ explicit ++ [ m.ownPkgs2 m.cli-tools ]);
  webOnly = per [ m.web { perSystem.web.apps.demo.dir = "demo"; } ];
  frontendOnly = eval [ m.frontend ];
  rustOnly = eval [ m.rust ];
  rust = rustOnly.allSystems.${system};
  uiOnly = eval [ m.ui ];
  gpui = { rust.gpui.enable = true; };
  gpuiOnly = eval [ m.rust gpui ];
  frameworks = [ "astro" "solidjs" "react" ];
  browser = name: { web.${name}.enable = true; };
  allTargets = [ m.rust gpui m.web ] ++ map browser frameworks;
  mixed = eval (allTargets ++ [ m.frontend m.ui ]);
  automatic = eval allTargets;
  webBase = eval [ m.web ];
  targets = [ ns.rust.gpui ns.web.astro ns.web.solidjs ns.web.react ns.web.playwright ];
  namespaced = eval targets;
  both = eval (targets ++ targets ++ allTargets ++ [
    ns.ui.default ns.ui.frontend m.frontend { web.playwright.enable = true; }
  ]);
  skipsDownload = imports:
    ((per imports).myDevShell.env.PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD or null) == "1";
  skillNames = cfg: builtins.attrNames cfg.aiSkills.skills;
  expected = cfg: additions: builtins.sort builtins.lessThan (skillNames cfg ++ additions);
  nativeSkills = [ "gpui" "gpui-async" ];
  browserSkills = [
    "chart-rendering" "data-viz-recharts" "design-reference-to-html"
    "frontend-design-anti-slop" "mobile-mock" "product-web-app"
    "product-website" "stageshow" "static-website-ui"
  ];
  collector = per [ m.ownPkgsBase {
    perSystem = { pkgs, ... }: {
      ownPkgs.unsupported = { }: null;
      ownPkgs.available = { }: pkgs.hello;
    };
  } ];

  # Reproduce a minimal existing consumer that selected its own foundations.
  minimal = per (with m; [ myLib moduleTypes extraLib pkgsArg devShell bash exposePkgs web ]);
  packages = cfg: builtins.sort builtins.lessThan (map (pkg: pkg.name) cfg.myDevShell.buildInputs);
  overlays = cfg: builtins.length cfg.pkgs.overlays;
  once = needle: text: builtins.length (lib.splitString needle text) == 2;
  singleInstaller = cfg: once "install-ai-skills" cfg.myDevShell.shellHooks.ai-skills;
  game = eval [ ns.game.default ];
  combined = eval [ ns.game.threeD ns.threeD.game ns.asset-storage.default ];
  tools = eval [ ns.threeD.blender ns.threeD.unreal ];
  checks = {
    game-storage = game.aiSkills.skills ? huggingface-git-xet
      && game.allSystems.${system}.myDevShell.git.lfs.enable
      && !(builtins.elem "blend" game.assetStorage.lfs.extensions);
    threeD-game = ns.game.threeD.key == ns.threeD.game.key
      && combined.assetStorage == (eval [ ns.game.default ns.threeD.default ]).assetStorage
      && lib.count (x: x == "png") combined.assetStorage.lfs.extensions == 1
      && builtins.elem "glb" combined.assetStorage.lfs.extensions;
    threeD-tools = builtins.elem "blend" tools.assetStorage.lfs.extensions
      && builtins.elem "uasset" tools.assetStorage.lfs.extensions
      && !(builtins.elem "pk3" tools.assetStorage.lfs.extensions);

    # Force module option checking even for modules not covered by a shell fixture.
    standalone = lib.all (body: builtins.isAttrs (per [ body ]))
      (builtins.attrValues (removeAttrs m [ "essentials" ]));
    stable-aliases = lib.all (name:
      let key = my.flakeModuleGroups.essentials.${name}.key;
      in m.essentials.${name}.key == key
        && (!(m ? ${name}) || m.${name}.key == key)
        && (!(my.flakeModuleGroups.utils ? ${name}) || my.flakeModuleGroups.utils.${name}.key == key)
    ) (builtins.attrNames my.flakeModuleGroups.essentials);
    namespace-aliases = ns.web.default.key == m.web.key
      && ns.rust.default.key == m.rust.key && ns.ui.default.key == m.ui.key
      && ns.ui.frontend.key == m.frontend.key
      && ns.ui.artifact-design.key == m.artifact-design.key
      && ns.referenceDocs.key == m.referenceDocs.key;
    namespace-frameworks = lib.all (name:
      let cfg = eval [ ns.web.${name} ];
      in cfg.web.${name}.enable && skillNames cfg == expected frontendOnly [ "flawless-ui-ux" ]
        && cfg.aiSkills.agentsMd.fragments ? ${name}
        && skipsDownload [ ns.web.${name} ]
    ) frameworks;
    namespace-gpui = let cfg = eval [ ns.rust.gpui ]; in
      cfg.rust.gpui.enable && skillNames cfg == skillNames gpuiOnly
      && !(cfg.allSystems.${system} ? web);
    namespace-mixed = skillNames namespaced == skillNames automatic
      && skillNames both == skillNames automatic
      && both.aiSkills.agentsMd.fragments == automatic.aiSkills.agentsMd.fragments
      && singleInstaller both.allSystems.${system}
      && packages both.allSystems.${system} == packages automatic.allSystems.${system}
      && overlays both.allSystems.${system} == overlays automatic.allSystems.${system};
    namespace-override = skillNames (eval [ ns.web.astro { web.astro.enable = false; } ])
      == skillNames webBase;
    playwright-defaults = !webBase.web.playwright.enable && skipsDownload [ ns.web.default ]
      && !(skipsDownload [ ns.web.playwright ])
      && !(skipsDownload [ m.web { web.playwright.enable = true; } ])
      && skillNames (eval [ ns.web.playwright ]) == skillNames webBase;
    playwright-chrome = skipsDownload [ ns.web.playwright { web.playwright.browser = "chrome"; } ];
    playwright-legacy = !(skipsDownload [ m.web { perSystem.web.skipPlaywrightBrowserDownload = false; } ])
      && skipsDownload [ ns.web.playwright { perSystem.web.skipPlaywrightBrowserDownload = true; } ];
    package-outputs = builtins.attrNames collector.expose.packages.own == [ "available" ];
    bin-standalone = lib.hasSuffix "/bin/nbuild" (per [ m.nix ]).bin.nbuild;
    web-alone = webOnly.ownPkgs ? flawless-ui-ux
      && lib.hasInfix "zellij" webOnly.expose.packages.web-all.text
      && singleInstaller webOnly && !(webOnly.myDevShell.shellHooks ? dotenv);
    minimal-web = singleInstaller minimal && minimal.ownPkgs ? flawless-ui-ux
      && builtins.isString minimal.devShells.default.drvPath
      && !(minimal.myDevShell.shellHooks ? configure-editors);
    ui-alone = skillNames uiOnly == expected (eval [ m.ai-skills ]) [
      "accessibility-states" "app-shell-navigation" "artifact-composition"
      "cjk-typography" "craft-polish" "design-system-baton" "empty-states"
      "form-layout" "loading-skeleton" "responsive-layout" "surface-elevation"
      "ui-design-system"
    ] && !(uiOnly.allSystems.${system} ? web) && !(uiOnly.allSystems.${system} ? rust);
    frontend-skills = skillNames frontendOnly == expected uiOnly browserSkills;
    rust-no-ui = !rustOnly.rust.gpui.enable && !(m ? gpui) && skillNames rustOnly == skillNames (eval [ m.ai-skills ]);
    web-defaults = skillNames webBase == expected (eval [ m.ai-skills ]) [ "flawless-ui-ux" ]
      && lib.all (name: !webBase.web.${name}.enable) frameworks
      && !(webBase.aiSkills.agentsMd.fragments ? ui);
    framework-alone = lib.all (name:
      let cfg = eval [ m.web (browser name) ];
      in skillNames cfg == expected frontendOnly [ "flawless-ui-ux" ]
        && cfg.aiSkills.agentsMd.fragments ? ui
        && lib.filter (key: cfg.aiSkills.agentsMd.fragments ? ${key}) frameworks == [ name ]
        && singleInstaller cfg.allSystems.${system}
    ) frameworks;
    framework-composition = skillNames automatic == skillNames mixed
      && singleInstaller automatic.allSystems.${system}
      && lib.all (name: automatic.aiSkills.agentsMd.fragments ? ${name}) frameworks
      && once "## UI implementation" automatic.aiSkills.agentsMd.fragments.ui;
    framework-opt-out = !((per (allTargets ++ [ { aiSkills.enable = false; } ])).myDevShell.shellHooks ? ai-skills);
    gpui-alone = skillNames gpuiOnly == expected uiOnly nativeSkills
      && gpuiOnly.allSystems.${system} ? rust
      && !(gpuiOnly.allSystems.${system} ? web)
      && singleInstaller gpuiOnly.allSystems.${system};
    mixed-ui = skillNames mixed == expected frontendOnly (nativeSkills ++ [ "flawless-ui-ux" ])
      && singleInstaller mixed.allSystems.${system}
      && once "## UI implementation" mixed.aiSkills.agentsMd.fragments.ui
      && overlays mixed.allSystems.${system} == overlays rust;
    frontend-alone = frontendOnly.aiSkills.skills ? stageshow
      && !(frontendOnly.aiSkills.skills ? flawless-ui-ux)
      && singleInstaller frontendOnly.allSystems.${system}
      && !(frontendOnly.allSystems.${system} ? web);
    shared-installer = lib.all singleInstaller [ diamond repeated grouped compat ];
    shared-packages = packages diamond == packages repeated
      && lib.count (pkg: (pkg.pname or null) == "flawless-ui-ux") diamond.myDevShell.buildInputs == 1;
    shared-overlays = overlays diamond == overlays webOnly && overlays repeated == overlays webOnly
      && overlays grouped == overlays compat;
    shared-group-hooks = once "/bin/dotenv" compat.myDevShell.shellHooks.dotenv
      && packages grouped == packages compat;
    shared-rust-overlay = overlays (per [ m.rust m.solana ]) == overlays rust;
    rust-alone = rust.ownPkgs ? kache && rust.myDevShell.cleanups ? cargo
      && rust.vscode.settings ? "rust-analyzer.server.path"
      && !(rust.myDevShell.shellHooks ? configure-editors);
    opt-out = !((per (parents ++ [ { aiSkills.enable = false; } ])).myDevShell.shellHooks ? ai-skills);
  };
in
lib.mapAttrs (name: ok: assert lib.assertMsg ok "module graph check failed: ${name}"; ok) checks
