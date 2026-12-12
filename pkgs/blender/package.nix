{ lib, makeWrapper }:

let
  version = "5.2.2";
in
(lib.darwin.installDmg {
  inherit version;
  appname = "Blender";
  url = "https://download.blender.org/release/Blender5.2/blender-${version}-macos-arm64.dmg";
  sha256 = "dc4125399b8bfefe283cc1624d6cfc7809d1cac20ace51072127eb371f31f210";
  meta = {
    description = "3D creation suite";
    homepage = "https://www.blender.org/";
    license = lib.licenses.gpl3Plus;
    mainProgram = "blender";
  };
}).overrideAttrs (old: {
  nativeBuildInputs = old.nativeBuildInputs ++ [ makeWrapper ];
  installPhase = old.installPhase + ''
    makeWrapper "$out/Applications/Blender.app/Contents/MacOS/Blender" "$out/bin/blender"
  '';
})
