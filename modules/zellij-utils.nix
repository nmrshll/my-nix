{ ... }:
{
  flake.flakeModules.zellij-utils = { ... }: {
    perSystem = { pkgs, lib, ... }: {
      options.zellijUtils.mkSession = lib.mkOption {
        type = lib.types.raw;
        readOnly = true;
        description = "Create a local Zellij launcher with one supervised process per pane.";
      };

      config.zellijUtils.mkSession = { name, panes, before ? "" }:
        let
          zellij = "${pkgs.zellij}/bin/zellij";
          paneRunner = ../utils/zellij-pane.py;
          layout = pkgs.writeText "${name}-layout.kdl" ''
            layout {
              pane split_direction="vertical" {
                ${lib.concatMapStringsSep "\n" (pane: ''
                  pane name=${builtins.toJSON pane.name} command="${pkgs.python3}/bin/python3" {
                    args "${paneRunner}" "${pkgs.writeShellScript "${name}-pane" pane.command}"
                  }
                '') panes}
              }
            }
          '';
          config = pkgs.writeText "${name}-config.kdl" ''
            on_force_close "quit"
            session_serialization false
            show_startup_tips false
            show_release_notes false
            keybinds {
              normal {
                bind "Ctrl c" { Quit; }
              }
            }
          '';
        in pkgs.writeShellScriptBin name ''
          set -euo pipefail
          ${before}
          session="${name}-$$"
          cleanup() {
            ${zellij} kill-session "$session" >/dev/null 2>&1 || true
            ${zellij} delete-session "$session" >/dev/null 2>&1 || true
          }
          trap cleanup EXIT
          trap 'exit 130' INT
          trap 'exit 143' TERM
          trap 'exit 129' HUP
          unset ZELLIJ ZELLIJ_SESSION_NAME
          ${zellij} --config ${config} --session "$session" --new-session-with-layout ${layout} <&0 &
          wait "$!"
        '';
    };
  };
}
