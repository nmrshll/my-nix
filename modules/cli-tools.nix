# thisFlake:
{ l, ... }: with builtins; let
  flakeModules.cli-tools = {
    perSystem = { pkgs, bash, ... }:
      let
        bin = l.mapAttrs (n: pkg: "${pkg}/bin/${n}") (scripts // { inherit (pkgs) tmux; });

        # shared zellij teardown helpers, spliced into zmux scripts: kill a
        # process tree (children first) and tear down one named session
        # gracefully (kill-session) with force fallback (delete-session
        # --force) when it lingers
        zmuxKillLib = ''
          _zmux_kill_tree() {
            _ksig="$1"; _kroot="$2"
            for _kchild in $(pgrep -P "$_kroot" 2>/dev/null); do _zmux_kill_tree "$_ksig" "$_kchild"; done
            kill "-$_ksig" "$_kroot" 2>/dev/null || true
          }
          _zmux_session_active() {
            "$1" list-sessions 2>/dev/null | awk -v s="$2" 'NF && $1 == s { found = 1 } END { exit !found }'
          }
          _zmux_teardown_session() {
            _tz="$1"; _ts="$2"
            if ! _zmux_session_active "$_tz" "$_ts"; then
              "$_tz" delete-session "$_ts" 2>/dev/null || true
              return 0
            fi
            "$_tz" kill-session "$_ts" 2>/dev/null || true
            _ti=0
            while [ "$_ti" -lt 10 ]; do
              _zmux_session_active "$_tz" "$_ts" || break
              _ti=$((_ti + 1)); sleep 0.5
            done
            if _zmux_session_active "$_tz" "$_ts"; then
              "$_tz" delete-session --force "$_ts" 2>/dev/null || true
              sleep 1
            fi
            "$_tz" delete-session "$_ts" 2>/dev/null || true
          }
        '';

        # debug-bash = ''
        #   local var_name="$1"
        #   if [ -n "${!var_name}" ]; then
        #       echo "DEBUG: $var_name='${!var_name}'"
        #   else
        #       echo "DEBUG: $var_name is not set or is empty"
        #   fi
        # '';

        scripts = with bash; l.mapAttrs pkgs.writeShellScriptBin {
          dotenv = ''
            # Source .env with `set -a` so quoted values (containing spaces) survive
            set -a; [ -f "${wd}/.env" ] && . "${wd}/.env" || true; set +a
          '';

          setdotenv = ''
            if [ -f "${wd}/.env" ] && [ ! -L "${wd}/.env" ]; then
              mkdir -p "${wd}/infra"; mv "${wd}/.env" "${wd}/infra/.env.bak.$(date +%Y%m%d%H%M%S)"
            fi
            case "$1" in
              "local"*)       ln -sf "${wd}/infra/local.env" "${wd}/.env" ;;
              "remote-dev"*)  ln -sf "${wd}/infra/remote-dev.env" "${wd}/.env" ;;
              "devnet"*)     ln -sf "${wd}/infra/devnet.env" "${wd}/.env" ;;
              "testnet"*)     ln -sf "${wd}/infra/testnet.env" "${wd}/.env" ;;
              "uat"*)         ln -sf "${wd}/infra/uat.env" "${wd}/.env" ;;
              "none"*)        rm "${wd}/.env" ;;

              *) echo "$1 is not a supported environment. Environments supported are [\"none\", \"local\", \"remote-dev\", \"uat\"]" >&2; exit 1
            esac
          '';

          env-switch = ''
            ROOT="$(git rev-parse --show-toplevel)"
            ENV_DIR="$ROOT/.config/envs"
            ENV_FILE="$ROOT/.env"

            backup_real_file() {
              if [ -f "$ENV_FILE" ] && [ ! -L "$ENV_FILE" ]; then
                mkdir -p "$ENV_DIR"
                mv "$ENV_FILE" "$ENV_DIR/.env.bak.$(date +%Y%m%d%H%M%S)"
              fi
            }

            current_env_name() {
              if [ -L "$ENV_FILE" ]; then
                basename "$(readlink "$ENV_FILE")" .env
              else
                echo "(none)"
              fi
            }

            case "''${1:-}" in
              --list|-l)
                [ ! -d "$ENV_DIR" ] && echo "No .envs/ directory." && exit 0
                echo "Available environments:"
                for f in "$ENV_DIR"/*.env; do
                  [ ! -f "$f" ] && continue
                  [ "$(basename "$f")" = "_shared.env" ] && continue
                  name="$(basename "$f" .env)"
                  marker="  "
                  [ -L "$ENV_FILE" ] && [ "$(readlink "$ENV_FILE")" = "$f" ] && marker="* "
                  echo "''${marker}$name"
                done
                ;;
              --get|-g)
                current_env_name
                ;;
              --init|-i)
                mkdir -p "$ENV_DIR"
                SHARED="$ENV_DIR/_shared.env"
                if [ ! -f "$SHARED" ]; then
                  if [ -f "$ENV_FILE" ] && [ ! -L "$ENV_FILE" ]; then
                    cp "$ENV_FILE" "$SHARED"
                    echo "Initialized _shared.env from existing .env"
                  else
                    : > "$SHARED"
                    echo "Initialized empty _shared.env"
                  fi
                else
                  echo "_shared.env already exists"
                fi
                ;;
              --new|-n)
                NAME="$2"
                if [ -z "$NAME" ]; then
                  echo "Usage: env-switch --new <name>" >&2
                  exit 1
                fi
                TARGET="$ENV_DIR/$NAME.env"
                if [ -f "$TARGET" ]; then
                  echo "Error: .envs/$NAME.env already exists" >&2
                  exit 1
                fi
                mkdir -p "$ENV_DIR"
                backup_real_file
                SHARED="$ENV_DIR/_shared.env"
                # save shared from current env before switching
                if [ -L "$ENV_FILE" ] && [ -f "$ENV_FILE" ] && grep -q '# --- shared ---' "$ENV_FILE"; then
                  sed -n '/# --- shared ---$/,/# --- end shared ---/{//!p}' "$ENV_FILE" > "$SHARED"
                fi
                if [ -f "$SHARED" ]; then
                  { echo "# --- shared ---"; cat "$SHARED"; echo "# --- end shared ---"; } > "$TARGET"
                else
                  : > "$TARGET"
                fi
                ln -sf "$TARGET" "$ENV_FILE"
                echo "Created and switched to $NAME"
                ;;
              "")
                current_env_name
                ;;
              *)
                NAME="$1"
                TARGET="$ENV_DIR/$NAME.env"
                if [ ! -f "$TARGET" ]; then
                  echo "Error: .envs/$NAME.env does not exist" >&2
                  exit 1
                fi
                backup_real_file
                SHARED="$ENV_DIR/_shared.env"
                # save shared from current env before switching
                if [ -L "$ENV_FILE" ] && [ -f "$ENV_FILE" ] && grep -q '# --- shared ---' "$ENV_FILE"; then
                  sed -n '/# --- shared ---$/,/# --- end shared ---/{//!p}' "$ENV_FILE" > "$SHARED"
                fi
                if [ -f "$SHARED" ]; then
                  tmp="$(mktemp)"
                  if grep -q '# --- shared ---' "$TARGET"; then
                    awk -v sf="$SHARED" '
                      /^# --- shared ---$/ { print; while((getline line < sf) > 0) print line; skip=1; next }
                      /^# --- end shared ---$/ { print; skip=0; next }
                      !skip
                    ' "$TARGET" > "$tmp"
                  else
                    { echo "# --- shared ---"; cat "$SHARED"; echo "# --- end shared ---"; cat "$TARGET"; } > "$tmp"
                  fi
                  mv "$tmp" "$TARGET"
                fi
                ln -sf "$TARGET" "$ENV_FILE"
                echo "Switched to $NAME"
                ;;
            esac
          '';
          env-shared = ''
            SHARED="$(git rev-parse --show-toplevel)/.envs/_shared.env"
            if [ ! -f "$SHARED" ]; then
              echo "No shared env found. Create .envs/_shared.env first."
              exit 1
            fi
            cat "$SHARED"
          '';


          # TMUX / ZELLIJ (TODO import)
          respawn_tmux = ''
            ${bin.tmux} kill-session -t session 2>/dev/null
            ${bin.tmux} new-session -d -s session
            ${bin.tmux} set-option -g remain-on-exit on
            ${bin.tmux} bind-key C-d kill-server # use Ctrl-b-d to kill all of tmux
          '';
          tmux_cmd = ''
            SESSION="$1"
            shift; CMD="$@"
            if ${bin.tmux} list-windows |grep $SESSION;
                then ${bin.tmux} split-window -h -t session:$SESSION ';' send-keys -t session:$SESSION "''${CMD}" ENTER ;
                else ${bin.tmux} new-window -n $SESSION ';' send-keys -t session:$SESSION "''${CMD}" ENTER;
            fi
          '';
          tmux_attach = ''${bin.tmux} attach'';
          mux = ''
            ${bin.respawn_tmux};
            while [[ $# -gt 1 ]]; do
              window_name="$1"; cmd="$2"; shift 2
              tmux_cmd "$window_name" "$cmd"
            done
            ${bin.tmux_attach}
          '';


          rip = ''
            case "''${1:-}" in
              --name|-n)
                NAME="$2"
                if [ -z "$${NAME}" ]; then printf "Missing name\n Usage: rip <name>\n"; exit 1; fi
                pkill -9 -f "$NAME"
                ;;
              --port|-p)
                PORT="$2"
                if [ -z "$${PORT}" ]; then printf "Missing port\n Usage: rip --port <port>\n"; exit 1; fi
                kill -9 $(lsof -t -i :"$PORT")
                ;;
              *)
                NAME="$1"
                if [ -z "$${NAME}" ]; then printf "Missing name\n Usage: rip <name>\n"; exit 1; fi
                pkill -9 -f "$NAME"
                printf "Running       ps auxww | grep $NAME \n"
                ps auxww | grep "$NAME" | grep -v grep | grep -v "rip $NAME"
                ;;
            esac
          '';

          pstree2 = ''
            pid=$1; while [ $pid -gt 1 ]; do ps -p $pid -o pid=,ppid=,comm= | awk '{print "  " prev $0; prev="  "}'; pid=$(ps -p $pid -o ppid=); done
          '';
          # pstree = ''${pkgs.pstree}/bin/pstree "$@" '';

          # force-kill ALL zellij sessions, regardless of which script spawned
          # them: ask zellij nicely first, then TERM/KILL the whole process
          # tree under every zellij process if sessions linger
          zellij-kill-all = ''
            ${zmuxKillLib}
            ZELLIJ="${pkgs.zellij}/bin/zellij"
            "$ZELLIJ" kill-all-sessions --yes 2>/dev/null || true
            _i=0
            while [ "$_i" -lt 10 ]; do
              [ -z "$("$ZELLIJ" list-sessions 2>/dev/null | grep . || true)" ] && break
              _i=$((_i + 1)); sleep 0.5
            done
            if [ -n "$("$ZELLIJ" list-sessions 2>/dev/null | grep . || true)" ]; then
              for _pid in $(pgrep -x zellij 2>/dev/null); do _zmux_kill_tree TERM "$_pid"; done
              sleep 2
              for _pid in $(pgrep -x zellij 2>/dev/null); do _zmux_kill_tree KILL "$_pid"; done
            fi
            "$ZELLIJ" delete-all-sessions --yes --force 2>/dev/null || true
          '';

          # run-net = ''set -x; surfpool start '';
          # dev = ''rip surfpool; ${mkPc [
          #     { name = "surfpool"; command = "set -x; surfpool start "; cleanup = "${bin.rip} surfpool"; }
          #     { name = "dev"; command = "npm run dev"; }
          #     { name = "logs"; command = "tail -f logs/app.log"; }
          #     { command = "watch src/"; } # name auto-derived from command
          #   ]}
          # '';


          # long-loop = ''for i in {1..1000000}; do echo "Processing number $i"; sleep 0.1; done'';
          # start = ''
          #   set -x
          #   ${pkgs.own.oxmgr}/bin/oxmgr start "${bin.run-net}" --name "$(${bin.oxns})-long-loop" --namespace "$(${bin.oxns})"
          #   ${pkgs.own.oxmgr}/bin/oxmgr logs "$(${bin.oxns})-long-loop" -f
          # '';
          # stop = ''
          #   set -x
          #   ${pkgs.own.oxmgr}/bin/oxmgr stop "$(${bin.oxns})-long-loop"
          #   ${pkgs.own.oxmgr}/bin/oxmgr rm "$(${bin.oxns})-long-loop"
          # '';
          # oxns = ''printf "${wd}" | md5sum | cut -c1-8'';
          # stop-all = ''
          #   set -x
          #   ${pkgs.own.oxmgr}/bin/oxmgr ls | grep "$(${bin.oxns})" | awk '{print $2}'| xargs ${pkgs.own.oxmgr}/bin/oxmgr stop
          # '';

          pc = ''${pkgs.process-compose}/bin/process-compose "$@" '';
        };



        # mkZmux [ { name; command; cleanup?; } ] (anonymous session, legacy)
        # mkZmux { session = "name"; commands = [ ... ]; } (named session:
        # any previous session with the same name - i.e. spawned by a
        # previous run of this same script - is torn down on launch,
        # gracefully first, forcefully if it lingers; other sessions are
        # left alone). Set supervise = true for process-group cleanup and
        # a dedicated session that also quits when the launcher is signaled.
        mkZmux = commandSetArg:
          let
            commandSet = if isList commandSetArg then commandSetArg else commandSetArg.commands;
            session = if isList commandSetArg then null else commandSetArg.session or null;
            supervise = !isList commandSetArg && (commandSetArg.supervise or false);

            teardownPrevious =
              if session == null then ""
              else ''
                ${zmuxKillLib}
                _zmux_teardown_session "${pkgs.zellij}/bin/zellij" "${session}"
              '';
            zellij = "${pkgs.zellij}/bin/zellij";
            sessionFlag =
              if supervise then ''--session "$_zmux_session"''
              else if session == null then ""
              else ''--session "${session}"'';

            mkCmd = cmd:
              let script = "${(pkgs.writeShellScriptBin "cmd" cmd)}/bin/cmd";
              in if supervise then pkgs.writeShellScript "zmux-supervised" ''
                exec ${pkgs.python3}/bin/python3 ${../utils/zellij-pane.py} ${script}
              '' else script;

            verticalTabsPlugin = pkgs.fetchurl {
              url = "https://github.com/cfal/zellij-vertical-tabs/releases/download/v0.1.0/zellij-vertical-tabs.wasm";
              sha256 = "sha256-UxCRtWqzvAAIvRTeGfcZheOrhYURDuAh747kE1ViAqI=";
            };
            mkGrantPluginPermissions = wasm_path: ''
              WASM="$1"
              PERMS_FILE="$HOME/Library/Caches/org.Zellij-Contributors.Zellij/permissions.kdl"
              if [ -z "${wasm_path}" ]; then echo "No .wasm at path: ${wasm_path}" >&2 ; exit 1 ; fi
              mkdir -p "$(dirname "$PERMS_FILE")"
              if grep -qF "${wasm_path}" "$PERMS_FILE" 2>/dev/null; then
                echo "Permissions already granted for ${wasm_path}"
              else
                cat >> "$PERMS_FILE" <<EOF
              "${wasm_path}" {
                  ChangeApplicationState
                  ReadApplicationState
              }
              EOF
                echo "Granted permissions for ${wasm_path}"
              fi
            '';

            shortcutsText = pkgs.runCommand "zellij-shortcuts.txt" { nativeBuildInputs = [ pkgs.python3 ]; } ''
              ${pkgs.zellij}/bin/zellij setup --dump-config > defaults.kdl
              python3 ${../utils/zellij-shortcuts.py} defaults.kdl > "$out"
            '';
            shortcutsPager = pkgs.writeShellScript "zellij-shortcuts" ''
              # Switch here rather than in the F1 binding: otherwise Zellij includes
              # F1 in its mode-switch keys and loses the shared Ctrl+ status-bar prefix.
              ${pkgs.zellij}/bin/zellij action switch-mode normal
              # Use a predictable pager: no user LESS options, q closes only help.
              export LESS= LESSOPEN= LESSCLOSE= LESSKEY= LESSKEYIN=
              exec ${pkgs.less}/bin/less --no-init --prompt='Shortcuts | arrows/PgUp/PgDn scroll | / search | q close' ${shortcutsText}
            '';
            shortcutsHint = pkgs.writeShellScript "zellij-shortcuts-hint" ''
              printf '\033[?25l\033[1;38;5;124;48;5;245m F1 keymaps \033[38;5;245;49m\033[0m'
              exec ${pkgs.coreutils}/bin/sleep infinity
            '';

            layoutContent = ''
              keybinds {
                  shared {
                      bind "F1" {
                          Run "${shortcutsPager}" {
                              floating true
                              close_on_exit true
                              name "Keyboard shortcuts"
                              x "5%"
                              y "5%"
                              width "90%"
                              height "90%"
                          }
                      }
                      // Toggle selectability (for resizing the pane)
                      bind "Alt s" {
                          MessagePlugin "file:${verticalTabsPlugin}" {
                              name "toggle_selectable"
                          }
                      }
                  }
                  shared_except "locked" {
                    bind "Alt up" { GoToPreviousTab; }
                    bind "Alt down" { GoToNextTab; }
                  }
              }
              layout {
                default_tab_template {
                  pane split_direction="vertical" {
                      pane size=18 borderless=true {
                          plugin location="file:${verticalTabsPlugin}" {
                              // Colorful style with custom indicators
                              format "#[fg=muted]{index} #[fg=none]{name}"
                              format_active "#[fg=accent]▶ {index} {name} #[fg=success]{indicators}"
                              indicator_active "●"
                              indicator_fullscreen "□"
                              indicator_sync "⇄"
                              max_name_length 14
                          }
                      }
                      children
                  }
                  pane size=1 split_direction="vertical" {
                      // One row: F1 first, then the unchanged, mode-aware status bar.
                      pane size=14 borderless=true command="${shortcutsHint}"
                      pane borderless=true {
                          plugin location="zellij:status-bar" {
                              // Show effect labels; omit the one-line UI's trailing ribbon/ellipsis.
                              classic true
                          }
                      }
                  }
                }
                ${l.concatStringsSep "\n" (map (entry: ''
                  tab name=${toJSON (entry.name or (l.strings.substring 0 20 entry.command))} {
                    pane name=${toJSON (entry.name or (l.strings.substring 0 20 entry.command))} focus=true command="${mkCmd entry.command}"
                  }
                '') commandSet)}
              }
            '';
            layout = pkgs.writeText "layout.kdl" layoutContent;
            config = pkgs.writeText "config.kdl" ''
              show_startup_tips false
              show_release_notes false
              on_force_close "quit"
              ${l.optionalString supervise ''
                session_serialization false
                keybinds {
                  normal {
                    bind "Ctrl c" { Quit; }
                  }
                }
              ''}
            '';
            cleanup-all = ''            ${l.concatStringsSep "\n" (map (entry:
              if entry ? cleanup then entry.cleanup else ""
            ) commandSet)}'';
            launch = ''${zellij} --config ${config} ${sessionFlag} --new-session-with-layout ${layout}'';
          in
          ''
            ${cleanup-all}
            ${teardownPrevious}
            ${mkGrantPluginPermissions verticalTabsPlugin}
          '' + (if supervise then ''
            _zmux_session="${if session == null then "zmux-$$" else session}"
            _zmux_cleanup() {
              ${zellij} kill-session "$_zmux_session" >/dev/null 2>&1 || true
              ${zellij} delete-session "$_zmux_session" >/dev/null 2>&1 || true
              ${cleanup-all}
            }
            trap _zmux_cleanup EXIT
            trap 'exit 130' INT
            trap 'exit 143' TERM
            trap 'exit 129' HUP
            unset ZELLIJ ZELLIJ_SESSION_NAME
            ${launch} <&0 &
            wait "$!"
          '' else ''
            set -x
            ${launch}
            ${cleanup-all}
          '');

        mkPc = commandSet:
          let
            processes = listToAttrs (map
              (entry:
                let name = entry.name or (l.strings.substring 0 20 entry.command);
                in {
                  inherit name;
                  value = {
                    command = entry.command;
                  };
                }
              )
              commandSet);
            pcConfig = {
              version = "0.5";
              inherit processes;
            };
            yaml = pkgs.writeText "process-compose.yaml" (builtins.toJSON pcConfig);
            cleanup-all = l.concatStringsSep "\n" (map
              (entry:
                if entry ? cleanup then entry.cleanup else ""
              )
              commandSet);
          in
          ''
            ${cleanup-all}
            set -x
            ${pkgs.process-compose}/bin/process-compose up -f ${yaml}
            ${cleanup-all}
          '';


        devDeps = [
          # pkgs.own.oxmgr
          pkgs.pstree
          pkgs.process-compose
        ];

      in
      {
        config.extraLib = { inherit mkZmux mkPc; };
        config.bin = bin;
        config.expose.packages = scripts;
        config.myDevShell.buildInputs = devDeps ++ (attrValues scripts);
        config.myDevShell.shellHooks.dotenv = ''. ${bin.dotenv}'';
      };
  };

in
{
  flake.flakeModules = flakeModules;
  flake.flakeModuleGroups = { utils = flakeModules; essentials = flakeModules; };
  imports = (attrValues flakeModules);
}
