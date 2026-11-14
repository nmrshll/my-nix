{ pkgs, lib }:
let
  version = "0.16.0";
in
(pkgs.lib.darwin.installDmg {
  inherit version;
  url = "https://github.com/hardbeat920/monocode/releases/download/v${version}/MonoCode_${version}_aarch64.dmg";
  sha256 = "sha256-kU5nGEGInJKATo+vpFx3F6tLWImmblJaT87en7uHfPM=";
  appname = "MonoCode";
  meta = {
    description = "GUI for coding agents";
    homepage = "https://usemono.dev";
    downloadPage = "https://github.com/hardbeat920/monocode/releases";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "monocode";
  };
}).overrideAttrs (old: {
  # Keep the complete upstream bundle, including its notarized signature.
  installPhase = old.installPhase + ''
    mkdir -p "$out/bin"
    cat > "$out/bin/monocode" <<EOF
    #!${pkgs.runtimeShell}
    exec "$out/Applications/MonoCode.app/Contents/MacOS/monocode" "\$@"
    EOF
    chmod +x "$out/bin/monocode"
  '';
  phases = old.phases ++ [ "installCheckPhase" ];
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    app="$out/Applications/MonoCode.app"
    test -x "$app/Contents/MacOS/monocode"
    test -f "$app/Contents/Resources/icon.icns"
    test "$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - \
      "$app/Contents/Info.plist")" = "com.monocode.desktop"
    test "$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - \
      "$app/Contents/Info.plist")" = "${version}"
    /usr/bin/lipo "$app/Contents/MacOS/monocode" -verify_arch arm64
    /usr/bin/codesign --verify --deep --strict "$app"
    "$SHELL" -n "$out/bin/monocode"
    runHook postInstallCheck
  '';
})
