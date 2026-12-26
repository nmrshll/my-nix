# thisFlake:
# AI skill sources, the module that installs them, and the bundles that name
# groups of them.
#
# The skill directories sit next to this file, so adding one is a directory
# plus a line in a bundle below; nothing outside this file needs to know where
# they live. `git`, `solana` and the web/frontend modules register their own
# skills through `aiSkills.skills` the same way.
let
  skillsDir = ./.;

  aiSkills = { config, lib, self, ... }:
    let
      cfg = config.aiSkills;
      skillDirectory = lib.types.addCheck lib.types.path
        (source: builtins.pathExists (source + "/SKILL.md"));
      normalizeFragment = name: value:
        let
          content = if builtins.isPath value then builtins.readFile value else value;
        in
        if builtins.match "[a-z0-9][a-z0-9_-]*" name == null then
          throw "aiSkills.agentsMd.fragments: invalid fragment name ${builtins.toJSON name}"
        else if !builtins.isString content || lib.strings.trim content == "" then
          throw "aiSkills.agentsMd.fragments.${name}: fragment must be non-empty text or a markdown file"
        else
          content;
    in
    {
      key = builtins.unsafeDiscardStringContext "${toString ./default.nix}#ai-skills";
      imports = [ (import ../devshell.nix).flake.flakeModules.devShell ];

      options.aiSkills = {
        enable = lib.mkEnableOption "copying declared AI skills into the consumer checkout" // {
          default = true;
        };
        agentsMd = {
          enable = lib.mkEnableOption "managing agents.md fragments in the consumer checkout" // {
            default = true;
          };
          file = lib.mkOption {
            type = lib.types.str;
            default = "AGENTS.md";
            example = lib.literalExpression "\"agents.md\"";
            description = ''
              Name of the agents file at the consumer checkout root. Must be a
              single file name without directories, e.g. "agents.md" for
              projects that use the lowercase spelling. Relative to the
              consumer's Git worktree root.
            '';
          };
          fragments = lib.mkOption {
            type = lib.types.attrsOf (lib.types.oneOf [ lib.types.lines lib.types.path ]);
            default = { };
            example = lib.literalExpression ''{ git-conventions = "## Git\n..."; }'';
            description = ''
              Named markdown fragments managed inside aiSkills.agentsMd.file.
              Each fragment is written between a pair of HTML-comment markers
              naming it (<!-- my-nix:agents-fragment:start NAME --> ...
              <!-- my-nix:agents-fragment:end NAME -->). On every dev-shell
              entry the hook replaces only the content between a fragment's
              markers, appends fragments it has not seen yet, and removes
              fragments that are no longer declared, leaving everything else
              in the file -- including anything written by hand -- untouched.
              A value is either markdown text or a path to a markdown file
              (tracked in Git, like skill sources). Keys use lowercase
              letters, digits, hyphens and underscores.
            '';
          };
        };
        skills = lib.mkOption {
          type = lib.types.attrsOf (lib.types.either skillDirectory (lib.types.functionTo lib.types.str));
          default = { };
          example = lib.literalExpression "{ review = ./skills/review; }";
          description = ''
            Skill directories contributed by this flake or its modules. Each
            directory must contain SKILL.md. For packaged skills, supply a
            function from pkgs to a store path string resolved per system.
            Keys are destination names under .agents/skills and use lowercase
            letters, digits, hyphens and underscores.
          '';
        };
      };

      config = {
        aiSkills.agentsMd.fragments.project-cache = lib.mkDefault ./project-cache.md;
        aiSkills.skills.feature-spec = ./feature-spec;
        perSystem = { pkgs, ... }:
          let
            flakeHash = builtins.hashFile "sha256" (self.outPath + "/flake.nix");
            python = pkgs.python3.withPackages (ps: [ ps.pyyaml ps.tomlkit ]);
            # Keep package outputs lazy until the installer is built.
            sources = lib.mapAttrs (_: source: if lib.isFunction source then source pkgs else source) cfg.skills;
            copyCommands = lib.mapAttrsToList
              (name: source:
                if builtins.match "[a-z0-9][a-z0-9_-]*" name == null then
                  throw "aiSkills.skills: invalid skill directory name ${builtins.toJSON name}"
                else
                  "install_skill ${lib.escapeShellArg name} ${lib.escapeShellArg "${source}"}")
              sources;
            skillSources = lib.escapeShellArgs (map (source: "${source}") (builtins.attrValues sources));
            fragmentsFile = pkgs.writeText "agents-md-fragments.json"
              (builtins.toJSON (builtins.mapAttrs normalizeFragment cfg.agentsMd.fragments));
            agentsSync = if cfg.agentsMd.enable && cfg.agentsMd.fragments != { } then ''
              ${python}/bin/python3 ${../sync-agents-md.py} "$repo" ${fragmentsFile} ${lib.escapeShellArg cfg.agentsMd.file}
            '' else "";
            installer = pkgs.writeShellScript "install-ai-skills" ''
              set -euo pipefail
              export PATH=${lib.makeBinPath [ pkgs.git pkgs.coreutils ]}:$PATH
              repo=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
              # nix develop can also be called from another checkout.
              [ -f "$repo/flake.nix" ] || exit 0
              hash=$(sha256sum < "$repo/flake.nix")
              [ "''${hash%% *}" = "${flakeHash}" ] || exit 0

              ${agentsSync}
              skills_dir="$repo/.agents/skills"
              if [ -L "$repo/.agents" ] || [ -L "$skills_dir" ]; then
                echo "ai-skills: skipping symlinked skills directory: $skills_dir" >&2
                exit 0
              fi
              mkdir -p -- "$skills_dir"
              duplicates=$(${python}/bin/python3 ${../sync-codex-skills.py} --identical-sources ${skillSources})

              install_skill() (
                if [ ! -f "$2/SKILL.md" ]; then
                  echo "ai-skills: missing $2/SKILL.md" >&2
                  exit 1
                fi
                dest="$skills_dir/$1"
                if [ -e "$dest" ] || [ -L "$dest" ]; then
                  exit 0
                fi
                if [[ $'\n'"$duplicates"$'\n' == *$'\n'"$2"$'\n'* ]]; then
                  exit 0
                fi
                staging=$(mktemp -d -- "$skills_dir/.$1.XXXXXX")
                trap 'rm -rf -- "$staging"' EXIT
                cp -R -- "$2/." "$staging/"
                chmod -R u+w -- "$staging"
                mv -T --no-clobber -- "$staging" "$dest"
              )

              ${lib.concatStringsSep "\n" copyCommands}

              # Manage a single gitignored section in .git/info/exclude for generated files.
              exclude_file="$repo/.git/info/exclude"
              mkdir -p -- "$(dirname "$exclude_file")"
              touch -- "$exclude_file"
              # Remove any previously managed section.
              ${python}/bin/python3 - "$exclude_file" <<'PY'
import sys
p = sys.argv[1]
start = "# my-nix:managed-start"
end = "# my-nix:managed-end"
lines = open(p).read().splitlines()
out = []
in_sec = False
for line in lines:
    if line.strip() == start:
        in_sec = True
        continue
    if line.strip() == end:
        in_sec = False
        continue
    if not in_sec:
        out.append(line)
open(p, "w").write("\n".join(out).rstrip("\n") + ("\n" if out else ""))
PY
              {
                echo "# my-nix:managed-start"
                echo ".agents/"
                echo ".codex/"
                echo "AGENTS.md"
                echo "# my-nix:managed-end"
              } >> "$exclude_file"

              exec ${python}/bin/python3 ${../sync-codex-skills.py} "$repo" "$@"
            '';
          in
          lib.mkIf cfg.enable {
            myDevShell.shellHooks.ai-skills = ''
              ${installer} || echo "ai-skills: could not sync skills" >&2
            '';
            myDevShell.scripts = {
              sync-ai-skills = "exec ${installer}";
              codex-local-skills = ''exec ${installer} --codex "$@"'';
            };
          };
      };
    };

  bundle = skills: {
    imports = [ aiSkills ];
    aiSkills.skills = builtins.listToAttrs (map (name: {
      inherit name;
      value = skillsDir + "/${name}";
    }) skills);
  };

  flakeModules = {
    ai-skills = aiSkills;

    frontend = {
      imports = [ (bundle [
        "accessibility-states"
        "app-shell-navigation"
        "artifact-composition" # Required by navigation and chart rendering.
        "chart-rendering"
        "cjk-typography"
        "craft-polish"
        "data-viz-recharts"
        "design-reference-to-html"
        "design-system-baton"
        "empty-states"
        "form-layout"
        "frontend-design-anti-slop"
        "loading-skeleton"
        "mobile-mock"
        "product-web-app"
        "product-website"
        "responsive-layout"
        "static-website-ui"
        "surface-elevation"
        "ui-design-system"
      ]) ];
      aiSkills.skills.stageshow = pkgs: "${pkgs.own.stageshow}/stageshow";
    };
    artifact-design = bundle [ "artifact-composition" "pitch-deck" ];
    git-xet = bundle [ "huggingface-git-xet" ];
    gpui = bundle [ "gpui-async" ];
  };
in
{
  flake.flakeModules = flakeModules;
  imports = builtins.attrValues flakeModules;
}
