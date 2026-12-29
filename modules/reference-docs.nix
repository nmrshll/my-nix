let
  referenceDocs = { config, lib, ... }:
    let
      inherit (lib) mkOption types;
      origin = types.submodule {
        options = {
          url = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Public landing page, or Git remote for the repo origin.";
          };
          path = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "Entry page path in the reference checkout.";
          };
          discovery = mkOption {
            default = null;
            type = types.nullOr (types.submodule {
              options = {
                type = mkOption { type = types.enum [ "llms-txt" "sitemap" "checkout" ]; };
                url = mkOption { type = types.nullOr types.str; default = null; };
                path = mkOption { type = types.nullOr types.str; default = null; };
              };
            });
            description = "Optional source of candidate pages for manual approval.";
          };
        };
      };
    in
    {
      options.referenceRepos = mkOption {
        default = { };
        type = types.attrsOf (types.submodule {
          options.origins = mkOption { type = types.attrsOf origin; };
          options.tags = mkOption {
            type = types.listOf types.nonEmptyStr;
            default = [ ];
            description = "Labels for filtering references with refs list --tag.";
          };
        });
        description = "Reference repositories and the origins of their documentation.";
      };

      options.referenceDocs.decisionsDirectory = mkOption {
        default = "reference-docs";
        type = types.str;
        description = "Directory for saved decisions, relative to the consuming repository.";
      };

      config.perSystem = { pkgs, ... }:
        let
          references = pkgs.writeText "reference-repos.json" (builtins.toJSON config.referenceRepos);
          python = pkgs.python3.withPackages (pythonPackages: [
            pythonPackages.beautifulsoup4
            pythonPackages.markdownify
          ]);
          refs = pkgs.writeShellApplication {
            name = "refs";
            runtimeInputs = [ pkgs.git ];
            text = ''
              export SSL_CERT_FILE="''${SSL_CERT_FILE:-${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt}"
              exec ${python}/bin/python3 ${./reference-docs.py} ${references} \
                --decisions-directory ${lib.escapeShellArg config.referenceDocs.decisionsDirectory} "$@"
            '';
          };
        in
        lib.mkIf (config.referenceRepos != { }) {
          myDevShell.buildInputs = [ refs ];
          expose.packages = { inherit refs; };
        };
    };
in
{
  flake.flakeModules = { inherit referenceDocs; };
}
