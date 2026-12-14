{ lib, stdenvNoCC, fetchFromGitHub, makeWrapper, quickshell, bash, jq
, coreutils, python3, libnotify, procps, xdg-utils, curl, gnugrep, gawk, gnused, qt6 }:
stdenvNoCC.mkDerivation {
  pname = "ukishima";
  version = "0-unstable-2026-12-13";
  src = fetchFromGitHub {
    owner = "amanhex";
    repo = "Ukishima";
    rev = "d336c388a04f6f51eb71071a91b454c4b71ac2db";
    hash = "sha256-BTjjZbrLB2X6HKWrbPO1i2PFLD24kUsavFEUEa2siY0=";
  };
  nativeBuildInputs = [ makeWrapper ];
  # Allow the caller to own static wallpaper and palette generation.
  postPatch = ''
    cp ${./StaticBackground.qml} StaticBackground.qml
    substituteInPlace shell.qml \
      --replace-fail 'ShellRoot {' 'ShellRoot { StaticBackground {}' \
      --replace-fail 'wallpaperBootProc.running = true;' \
      'wallpaperBootProc.running = Quickshell.env("UKISHIMA_STATIC") !== "1";'
    substituteInPlace Singletons/Walls.qml --replace-fail 'if (liveProc.running)' \
      'if (Quickshell.env("UKISHIMA_STATIC") === "1" || liveProc.running)'
    sed -i '1a [ "$UKISHIMA_STATIC" != 1 ] || exit 0' scripts/wallpaper.sh
  '';
  installPhase = ''
    runHook preInstall
    dest=$out/share/ukishima
    mkdir -p "$dest" "$out/bin"
    cp -R *.qml *.json *.conf launch.sh Singletons components lib lockscreen scripts sound surfaces LICENSE "$dest/"
    patchShebangs "$dest"
    makeWrapper "$dest/launch.sh" "$out/bin/ukishima" \
      --prefix QT_PLUGIN_PATH : "${qt6.qtimageformats}/${qt6.qtbase.qtPluginPrefix}" \
      --prefix PATH : ${lib.makeBinPath [ quickshell bash jq coreutils python3 libnotify procps xdg-utils curl gnugrep gawk gnused ]}
    runHook postInstall
  '';
  meta = {
    description = "Quickshell island and dock for Niri and Hyprland";
    homepage = "https://github.com/amanhex/Ukishima";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "ukishima";
  };
}
