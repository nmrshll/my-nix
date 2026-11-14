{ lib }:

let
  version = "1.4.258";
in
(lib.darwin.installDmg {
  inherit version;
  url = "https://github.com/stablyai/orca/releases/download/v${version}/orca-macos-arm64.dmg";
  sha256 = "sha256-EBo0Ugl+wwPvQ7Xl/waobfqMU04XFUyFvgqSl+ulUZk=";
  appname = "Orca";
  meta = {
    description = "Desktop app for running coding agents";
    homepage = "https://github.com/stablyai/orca";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "orca";
  };
}).overrideAttrs (old: {
  installPhase = old.installPhase + ''
    mkdir -p "$out/bin"
    ln -s "$out/Applications/Orca.app/Contents/MacOS/Orca" "$out/bin/orca"
  '';
})
