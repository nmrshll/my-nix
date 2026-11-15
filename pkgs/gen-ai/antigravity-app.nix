{ fetchurl, upstream }:

# nixpkgs-unstable's desktop app is older than the current official release.
upstream.overrideAttrs (old: {
  version = "2.32.1";
  src = fetchurl {
    url = "https://storage.googleapis.com/antigravity-public/antigravity-hub/2.32.1-6001966350991360/darwin-arm/Antigravity.zip";
    hash = "sha256-INvz+W9QqqqDoqmrzduB3bkOwHPqDid2c3EmzxzbRjo=";
  };
  passthru = (old.passthru or { }) // { buildId = "6001966350991360"; };
})
