{ fetchurl, upstream }:

# nixpkgs-unstable's desktop app is older than the current official release.
upstream.overrideAttrs (old: {
  version = "2.32.0";
  src = fetchurl {
    url = "https://storage.googleapis.com/antigravity-public/antigravity-hub/2.32.0-6141816156848128/darwin-arm/Antigravity.zip";
    hash = "sha256-LhqZvZ2qLCZW5kMd2dT1qSMBjDas61e/nJbrgAQ6S14=";
  };
  passthru = (old.passthru or { }) // { buildId = "6141816156848128"; };
})
