{
  imports = [ ./browsers/brave-settings ];
  config.perSystem = { pkgs, ... }: {
    # Browser management CLI is not packaged by the pinned nixpkgs.
    ownPkgs.puppeteer-browsers = {}:
      pkgs.callPackage ./browsers/puppeteer-browsers/package.nix { nodejs = pkgs.nodejs_24; };
  };
}
