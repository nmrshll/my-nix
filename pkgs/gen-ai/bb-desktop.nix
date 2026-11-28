{ pkgs, lib }:
let
  version = "0.50.1";
in
(lib.darwin.installDmg {
  inherit version;
  appname = "bb";
  url = "https://github.com/get-bb/bb/releases/download/desktop-v${version}/bb-${version}-arm64.dmg";
  sha256 = "sha256-lDiNQ59qG4GwDl4YGcAx8RK1GIEVzSP7kfHTydoeSh8=";
  meta = {
    description = "Desktop IDE for coding agents";
    homepage = "https://github.com/get-bb/bb";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "bb-desktop";
  };
}).overrideAttrs (old: {
  pname = "bb-desktop";
  installPhase = ''
    mkdir -p "$out/Applications/bb.app" "$out/bin"
    COPYFILE_DISABLE=1 cp -R ./Contents "$out/Applications/bb.app/Contents"
    cat > "$out/bin/bb-desktop" <<EOF
    #!${pkgs.runtimeShell}
    exec /usr/bin/open -a "$out/Applications/bb.app" --args "\$@"
    EOF
    chmod +x "$out/bin/bb-desktop"
  '';
  phases = old.phases ++ [ "installCheckPhase" ];
  doInstallCheck = true;
  installCheckPhase = ''
    app="$out/Applications/bb.app"
    test "$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")" = "${version}"
    executable=$(/usr/bin/plutil -extract CFBundleExecutable raw -o - "$app/Contents/Info.plist")
    /usr/bin/lipo "$app/Contents/MacOS/$executable" -verify_arch arm64
    /usr/bin/codesign --verify --deep --strict "$app"
  '';
})
