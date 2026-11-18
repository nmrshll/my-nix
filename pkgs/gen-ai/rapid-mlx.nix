{ pkgs, lib }:
let
  version = "1.0.4";
in
(pkgs.lib.darwin.installDmg {
  inherit version;
  url = "https://github.com/raullenchai/Rapid-MLX/releases/download/rapid-mac-v${version}/rapid-mlx-desktop.dmg";
  sha256 = "sha256-nOy0vYivgAMYS0sKRFI3gv/tGz9N94hsWXA98jBM6E8=";
  appname = "Rapid-MLX Desktop";
  meta = {
    description = "Local MLX inference server and CLI for Apple Silicon";
    homepage = "https://github.com/raullenchai/Rapid-MLX";
    license = lib.licenses.asl20;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "aarch64-darwin" ];
    mainProgram = "rapid-mlx";
  };
}).overrideAttrs (old: {
  # The signed desktop distribution contains upstream's self-contained,
  # hash-locked Python sidecar and its CLI. Keep its relative layout intact.
  installPhase = ''
    /usr/bin/codesign --verify --deep --strict .
    mkdir -p "$out/libexec" "$out/bin"
    cp -R Contents/Resources/rapid-mlx "$out/libexec/rapid-mlx"
    cat > "$out/bin/rapid-mlx" <<EOF
    #!${pkgs.runtimeShell}
    exec "$out/libexec/rapid-mlx/bin/rapid-mlx" "\$@"
    EOF
    chmod +x "$out/bin/rapid-mlx"
  '';
  dontFixup = true;
  phases = old.phases ++ [ "installCheckPhase" ];
  doInstallCheck = true;
  installCheckPhase = ''
    test "$($out/bin/rapid-mlx --version)" = "rapid-mlx ${version}"
    "$out/bin/rapid-mlx" --help >/dev/null
    "$out/bin/rapid-mlx" serve --help >/dev/null
  '';
})
