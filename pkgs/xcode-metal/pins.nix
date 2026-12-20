{ lib, darwin, requireFile, version, metalVersion, metalHash, metalBuild }:
let
  attr = "xcode_${lib.replaceStrings [ "." ] [ "_" ] version}_Apple_silicon";
  # Xcode 26 ships Metal as a separate MobileAsset. xcodebuild uses the
  # component build ID, whereas the mounted asset uses a numeric version.
  releases."26.1"."17.2.54.0" = {
    hash = "sha256-3SnruHVz7Pyxe6ZRyEi0RIIj8nK+tN4igxxVRuEUKQs=";
    build = "17B54";
  };
  releases."26.2"."17.3.7003.10" = {
    hash = "sha256-4GjtNzFw2fA3kwZeFqzQe59aQmJrd6YL7Kqi8RkmH8U=";
    build = "17C7003j";
  };
  release = releases.${version}.${metalVersion} or {};
  hash = if metalHash != null then metalHash else release.hash or null;
in {
  xcode = darwin.${attr} or (throw "No darwin.${attr} in this project's nixpkgs");
  build = if metalBuild != null then metalBuild else release.build or null;
  metal = if hash == null then null else requireFile {
    name = "Metal.xctoolchain";
    hashMode = "recursive";
    sha256 = hash;
    message = "Run nix run .#provision-xcode for Xcode ${version} and Metal ${metalVersion}.";
  };
}
