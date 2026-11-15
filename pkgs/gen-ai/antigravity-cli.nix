{ fetchurl, upstream }:

# nixpkgs-unstable's CLI is older than the current official release.
upstream.overrideAttrs (old: {
  version = "1.5.9";
  src = fetchurl {
    url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.9-4515810895593472/darwin-arm/cli_mac_arm64.tar.gz";
    hash = "sha256-UfuOt+GMU9RmXwBDt2HwT00NSy6wRrrGwty+Mkc7Wy4=";
  };
  passthru = (old.passthru or { }) // { wholeVersion = "1.5.9-4515810895593472"; };
})
