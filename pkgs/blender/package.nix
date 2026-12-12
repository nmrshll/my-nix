{ lib, makeWrapper }:

let
  version = "5.3.1";
in
(lib.darwin.installDmg {
  inherit version;
  appname = "Blender";
  url = "https://download.blender.org/release/Blender5.3/blender-${version}-macos-arm64.dmg";
  sha256 = "06033f8b57a87dc29cd93ad0046cb9b8aabfdcc7f03414bf31d652670da7288f";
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
