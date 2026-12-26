# Composing flake modules

Use `inputs.my-nix.modules` to select tools and frameworks in a flake-parts
project. For a GPUI app with an Astro site, SolidJS islands and tests
using an installed Chrome browser, use

```nix
imports = with inputs.my-nix.modules; [
  rust.gpui
  web.astro
  web.solidjs
  web.playwright
  referenceDocs
];
web.playwright.browser = "chrome";
```

| Under `inputs.my-nix.modules` | Available imports |
| --- | --- |
| `web` | `default`, `astro`, `solidjs`, `react`, `playwright` |
| `rust` | `default`, `gpui` |
| `ui` | `default`, `frontend`, `artifact-design` |

Use `web.default` or `rust.default` for the base toolchain alone.
Each specialization imports that same base and sets its flake-level
`.enable` option with `lib.mkDefault true`. An explicit option wins.
Other public modules such as `referenceDocs` retain their top-level names.
Discover available web imports with `nix eval .#modules.web --apply builtins.attrNames`.

Existing `flakeModules` and `flakeModuleGroups` imports still work and can
be mixed with these names. For example, `modules.ui.frontend` and
`flakeModules.frontend` share one module identity. Continue to import
groups through `flakeModuleGroups`.

## Dependencies by base module name

[The graph](../module-graph.nix) declares the direct prerequisites. These
are some of the important paths through it.

| Import | What it brings in |
| --- | --- |
| `web` | [Web tooling](web.md), the Zellij launcher helper, Bash fragments, the package group for Flawless UI/UX and the skill installer |
| `ui` | [Shared UI skills](ai-skills.md) and the skill installer |
| `frontend` | `ui`, browser skills and the package group for Stageshow |
| `ai-skills` | Development shell and skill synchronization |
| `rust` | Programming packages, Rust overlay, editor settings options and the base skill installer |
| `solana` | The shared Rust overlay and its own tools and skills |
| `ownPkgs_*` | Package collector, overlay and package export options |
| `cli-tools` | The launcher helper plus CLI tools and the dotenv hook |
| `editors` | Settings options plus the hooks that write editor configuration |

The launcher and settings options can be shared without enabling the
dotenv or editor hooks. Import `cli-tools` or `editors` for those hooks.
The `utils` and `essentials` groups and the legacy `flakeModules.essentials`
attribute set share the same module identities as direct imports.
`ownPkgs2` keeps its historical package selection.

## Framework selection

Imports declare unconditional dependencies. For framework-specific guidance,
use the flake-level switches in [web](web.md) and [Rust](rust.md).
Each of `web.astro.enable`, `web.solidjs.enable` and `web.react.enable`
requests frontend skills. `rust.gpui.enable` requests shared UI skills
and both GPUI skills. The installer combines these requests with direct
imports of `ui` and `frontend` before registering each bundle once.
This keeps the import graph independent of evaluated options.

## Adding a module

1. Declare the module under `flake.flakeModules.<name>` in a file under
   `modules/` or `utils/`. Declaration files are read before consumer
   evaluation. Use the inner module function for consumer arguments such
   as `self`, `config`, and `pkgs`.
2. Add direct prerequisites to `requires` in `module-graph.nix`. A module
   without prerequisites needs no entry. Keep conditional behavior in
   configuration, such as `lib.mkIf`. The graph rejects unknown dependencies
   and cycles with the import path.
3. Add a module to a group only if every consumer of that group should
   enable it. Exporters do not need to import themselves. The graph gives
   each module a key scoped to this source tree and its name. Reuse that
   module through the graph instead of importing its raw definition.
4. For a framework backed by an existing switch, add its name to the
   corresponding `namespace` list in `module-graph.nix`. These wrappers are
   only exported to consumers so publishing the flake leaves the switches off.
5. Exercise the import alone and alongside a second consumer of its
   prerequisites in [the graph tests](../tests/module-graph.nix).

Run the focused checks from the repository root. They evaluate the module
configuration without activating any shell or installing project skills.

```sh
nix eval --impure --json --expr 'import ./tests/module-graph.nix {}'
nix eval --json .#checks --apply 'builtins.mapAttrs (_: checks: builtins.fromJSON checks.module-graph.text)'
```
