{ lib }:
let
  version = "0.10.1";
in
(lib.darwin.installDmg {
  inherit version;
  appname = "Handy";
  url = "https://github.com/cjpais/Handy/releases/download/v${version}/Handy_${version}_aarch64.dmg";
  sha256 = "sha256-fN713n0b/OpwgTMguJdUDL6tIZD1KA222XYKWeWZVGM=";
  meta = {
    description = "Official signed Handy transcription app for Apple Silicon";
    homepage = "https://github.com/cjpais/Handy";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}).overrideAttrs (old: {
  pname = "handy-desktop-seed";
  installPhase = ''
    mkdir -p "$out/Applications/Handy.app"
    COPYFILE_DISABLE=1 cp -R ./Contents "$out/Applications/Handy.app/Contents"
  '';
  phases = old.phases ++ [ "installCheckPhase" ];
  doInstallCheck = true;
  installCheckPhase = ''
    app="$out/Applications/Handy.app"
    test "$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")" = "${version}"
    /usr/bin/lipo "$app/Contents/MacOS/handy" -verify_arch arm64
    /usr/bin/codesign --verify --deep --strict -R='identifier "com.pais.handy" and anchor apple generic and certificate leaf[subject.OU] = "UWFLB4GC25"' "$app"
  '';
})
