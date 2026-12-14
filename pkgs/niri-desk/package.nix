{ lib, rustPlatform, pkg-config, libxkbcommon, wayland, makeWrapper, niri }:

# Local prototype. No upstream package exists for our Niri controls.
rustPlatform.buildRustPackage {
  pname = "niri-desk";
  version = "0.1.0";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [ ./Cargo.toml ./Cargo.lock ./src ];
  };
  cargoLock.lockFile = ./Cargo.lock;
  nativeBuildInputs = [ pkg-config makeWrapper ];
  buildInputs = [ libxkbcommon wayland ];
  postFixup = ''
    wrapProgram "$out/bin/niri-desk" \
      --prefix PATH : ${lib.makeBinPath [ niri ]} \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ libxkbcommon wayland ]}
  '';
  meta = {
    description = "Window selector and drawers for Niri";
    platforms = lib.platforms.linux;
    mainProgram = "niri-desk";
  };
}
