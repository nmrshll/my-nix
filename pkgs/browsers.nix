{
  imports = [ ./browsers/brave-settings ];
  config.perSystem = { pkgs, ... }: {
    # Brave's MV2 installer requires a Brave service header. Keep the signed
    # CRX from brave://settings/extensions/v2 intact for offline installation.
    # https://brave-core-ext.s3.brave.com/release/jcokkipkhhgiakinbnnplhkdbjbgcgpe/extension_1_78_0.crx
    ownPkgs.brave-ublock-origin = {}:
      let version = "1.78.0"; in
      pkgs.runCommand "brave-ublock-origin-${version}.crx" {
        inherit version;
        src = ./browsers + "/ublock-origin-${version}.crx";
      } ''
        cp "$src" "$out"
      '';

    # Browser management CLI is not packaged by the pinned nixpkgs.
    ownPkgs.puppeteer-browsers = {}:
      pkgs.callPackage ./browsers/puppeteer-browsers/package.nix { nodejs = pkgs.nodejs_24; };
  };
}
