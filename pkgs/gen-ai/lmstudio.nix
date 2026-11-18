{ pkgs, lib }:
let
  version = "0.4.28-2";
in
(pkgs.lib.darwin.installDmg {
  inherit version;
  url = "https://installers.lmstudio.ai/darwin/arm64/${version}/LM-Studio-${version}-arm64.dmg";
  sha256 = "sha256-+L5jTx7quqGdkATW3ouL+M2AWiLjSx+VONTXAs+IR3U=";
  appname = "LM Studio";
  meta = {
    description = "Desktop app for running local language models";
    homepage = "https://lmstudio.ai/";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "lms";
  };
}).overrideAttrs (old: {
  # Do not copy Finder metadata or the DMG's macOS access-control attributes
  # into the Nix store; Nix cannot normalize the latter on some macOS versions.
  installPhase = ''
    mkdir -p "$out/Applications/LM Studio.app"
    COPYFILE_DISABLE=1 cp -R ./Contents "$out/Applications/LM Studio.app/Contents"
    mkdir -p "$out/bin"
    ln -s "$out/Applications/LM Studio.app/Contents/Resources/app/.webpack/lms" "$out/bin/lms"
  '';
  phases = old.phases ++ [ "installCheckPhase" ];
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    app="$out/Applications/LM Studio.app"
    test -x "$out/bin/lms"
    test "$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")" = "ai.elementlabs.lmstudio"
    test "$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")" = "0.4.28+2"
    /usr/bin/lipo "$out/bin/lms" -verify_arch arm64
    /usr/bin/codesign --verify --deep --strict "$app"
    runHook postInstallCheck
  '';
})
