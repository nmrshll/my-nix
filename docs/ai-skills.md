# AI skills in development shells

Import `my-nix.flakeModules.ai-skills` in a project flake to enable skill
installation. The project and any modules it imports can contribute to
`aiSkills.skills`.

```nix
imports = [ my-nix.flakeModules.ai-skills ];
aiSkills.skills.review = ./skills/review;
```

A skill source is a directory containing `SKILL.md` and any supporting files.
Track those files in Git so Nix includes them in the flake source. Use a
distinct name for each skill contributed by a module.

For a skill bundled with a package, supply a function that takes the
system's `pkgs` and returns the skill directory as a store path string.
The installer checks for `SKILL.md` when it runs, so evaluation never
needs to build the package. For example, the [web module](web.md) uses

```nix
aiSkills.skills.flawless-ui-ux = pkgs:
  let cli = pkgs.own.flawless-ui-ux;
  in "${cli}/${cli.skillDir}";
```

In my-nix the local sources and the module live together in `modules/skills/`: one
`default.nix` declares `ai-skills` and the bundles (`ui`, `frontend`,
`artifact-design`, `git-xet`), and each skill is a directory beside
it.

## Choosing UI skills

Choose framework options at the flake level. All systems share the same
checkout and skill selection. Direct imports of `ui` and `frontend` are
also available for projects that only need the skills.

| Module or option | What it adds |
| --- | --- |
| `flakeModules.ui` | Design systems, composition, navigation, responsive layout, accessibility, CJK typography, forms, empty and loading states, elevation and polish |
| `rust.gpui.enable` | Shared UI skills, `gpui` and `gpui-async` |
| `web.astro.enable`, `web.solidjs.enable`, `web.react.enable` | Each adds frontend and shared UI skills plus its own AGENTS.md guidance |
| `flakeModules.frontend` | `ui` plus browser design, chart rendering, HTML, mobile mockups, web apps and sites, including [Stageshow](https://github.com/benjitaylor/skills/tree/299140fafd08df55a9c234e610c3f64af3f45531/stageshow) for product illustrations and animated UI demos |
| [`flakeModules.web`](web.md) | Node, a package manager, web scripts and the Flawless UI/UX skill and CLI |

For a project with native and browser targets, use

```nix
imports = with inputs.my-nix.flakeModules; [ rust web ];
rust.gpui.enable = true;
web.astro.enable = true;
web.solidjs.enable = true;
```

All four switches default to false. Multiple requests for the same bundle
register its skills and guidance once, including explicit imports.

The shared UI bundle supplies a default `aiSkills.agentsMd.fragments.ui` hint
to use the target renderer's controls and layout when adapting examples.
The shared guides retain their upstream web examples. Neither `ui` nor
`rust.gpui.enable` enables the web toolchain. The `frontend` and `web` modules remain
independent.

## Stageshow

Stageshow shares one set of upstream examples, references, assets and
filming scripts. Its entry point follows the target app's framework and
defaults to SolidJS for greenfield scenes. The SolidJS guide includes a
native timeline and a small TSX example. React projects use the original
kit through `upstream.md`. This choice happens when the agent reads the
skill, so a mixed workspace needs no flake-level framework switch.

Shell entry does not install npm dependencies. To run the optional
playground, follow the skill's README with Node 20.19 or newer.
For web tooling, import `web` and enable the appropriate framework.

## Installation

Enter the default dev shell from the consumer's Git worktree, with the
consumer's `flake.nix` at the worktree root. The hook copies missing
directories into `.agents/skills/` in that worktree. If a global skill
directory contains exactly the same files, byte for byte, the hook skips the
skill directory and the agent can use the global copy. A skill that differs
in any supporting file is copied. Each installed copy is writable and can be
tracked as part of the project. Set `aiSkills.enable = false` to turn
off the hook.

### Automatic updates

On shell entry or `sync-ai-skills`, the installer compares each local
skill with its last installed fingerprint. It stores fingerprints under
`my-nix-skills/` in the worktree's private Git directory, outside the
skill files. No running shell polls for upstream changes. Updates follow
the source selected by the project's flake.

- An unchanged skill follows the new source, including added and removed
  files. An identical copy stays in place.
- An edit, addition, deletion, executable-bit change, or symlink protects
  the whole skill. Restore the original tree to resume automatic updates.
  To merge changes manually, move the local directory outside
  `.agents/skills/`, run `sync-ai-skills`, then reapply your edits.
- On first sync, a matching copy is adopted. The exact original Stageshow
  1.1.1 directory from before the SolidJS adaptation is also recognized by
  its fingerprint in `modules/skills/legacy.json`. Other unrecognized
  versions are preserved because the installer has no record of local edits.
- Removing a declaration leaves existing project files in place.

### Codex discovery

After copying, the hook reads the frontmatter names of skills under the
worktree root's `.agents/skills/`. It adds path-specific disable rules to
`.codex/config.toml` for matching skills in `~/.agents/skills/`, Codex's
user and bundled skill directories, and `/etc/codex/skills/`. The
generated paths are machine-specific,
so keep those entries out of shared commits. Existing settings and manually
written rules stay in the file. The hook replaces only its own rules, including
removing stale rules when a local skill is removed or renamed.

Run `sync-ai-skills` from the dev shell after editing skill metadata or when
direnv reuses a cached environment. Project config requires a trusted
checkout. Some Codex clients read the project config but apply skill
disable rules only when passed at launch. In that case, start the CLI
with `codex-local-skills` from the dev shell. It syncs the rules and passes
them to that Codex process. An already running desktop client uses its own
configuration.

## Managing fragments in the agents file

The same module can manage named markdown fragments inside the project's
agents file (`AGENTS.md` by default). Modules and projects contribute
fragments through `aiSkills.agentsMd.fragments`, either as inline markdown
or as a path to a markdown file tracked in Git:

```nix
imports = [ my-nix.flakeModules.ai-skills ];

aiSkills.agentsMd.fragments = {
  git-conventions = ''
    ## Git

    Use short, imperative commit messages.
  '';
  testing = ./agents/testing.md;
};
```

The `git` module contributes a `commit-messages` fragment by default, which
nudges agents to use that skill for commit subjects; consumers can override
it by setting `aiSkills.agentsMd.fragments.commit-messages` themselves.

On every dev-shell entry, the setup hook wraps each fragment in a pair of
HTML-comment markers naming it and replaces only the content between them:

```markdown
<!-- my-nix:agents-fragment:start git-conventions -->
## Git

Use short, imperative commit messages.
<!-- my-nix:agents-fragment:end git-conventions -->
```

That makes the sync idempotent and safe to rerun:

- Changed fragment content overwrites the previously managed paragraph.
- A fragment that is removed from the configuration has its markers and
  content removed on the next entry.
- A fragment that has not been seen yet is appended in name order.
- Everything outside the markers is preserved exactly, including anything
  written by hand before, between or after managed fragments, and manual
  edits *inside* a managed block are overwritten on the next entry.
- If the markers in the file are malformed (unterminated, nested or
  duplicated), the hook reports an error and leaves the file untouched
  rather than guessing. A symlinked agents file is skipped with a warning.

If the project uses the lowercase spelling, set
`aiSkills.agentsMd.file = "agents.md";` (it must be a plain file name
without directories). Set `aiSkills.agentsMd.enable = false` or
`aiSkills.enable = false` to turn the sync off. Runner: `sync-ai-skills`
reruns the same sync manually, like the skill sync.

The modules below register skills through the same option. A module that
registers skills also imports `ai-skills`, which contributes `feature-spec`.

| Module | Skills |
| --- | --- |
| `git` | `changelog`, `commit-messages` |
| `git-xet` | `huggingface-git-xet`, with references, scripts and tests |
| `ui` | Shared interface design and interaction guidance |
| `frontend` | `ui` plus browser skills and Stageshow |
| `web` | Flawless UI/UX and its CLI |
| `artifact-design` | `artifact-composition`, `pitch-deck` |
| `rust` with `rust.gpui.enable` | `ui` plus `gpui` and `gpui-async` |
| `solana` | `anchor-test-surfpool`, `litesvm-test-setup` |

The Open Design skills come from the same MIT-licensed
[upstream revision](https://github.com/opencoworkai/open-codesign/tree/b94d7156bf4aeb2c79892c91dc9934911a4e3741/apps/desktop/resources/templates/skills)
that Home Manager exposes globally. Each copy includes its license.

The default `project-cache` fragment directs agents to keep reproducible
working files under the checkout's `.cache/` and register cleanup actions
in `myDevShell.cleanups` when adding file producers. Projects can override
`aiSkills.agentsMd.fragments.project-cache`. Existing pinned consumers
receive this on their next shell entry after updating my-nix.
