{ stdenvNoCC, fetchurl, lib }:
stdenvNoCC.mkDerivation rec {
  pname = "ollama";
  version = "0.40.16";
  src = fetchurl {
    url = "https://github.com/ollama/ollama/releases/download/v${version}/ollama-darwin.tgz";
    hash = "sha256-p0NxdJQxXafNNSmCuAX2uZLUtEUsoRf9X7+GxO5G/KA=";
  };
  sourceRoot = ".";
  dontFixup = true;
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/libexec/ollama" "$out/bin"
    cp -R ./. "$out/libexec/ollama/"
    ln -s "$out/libexec/ollama/ollama" "$out/bin/ollama"
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    test -x "$out/bin/ollama"
    test -x "$out/libexec/ollama/llama-server"
    test -f "$out/libexec/ollama/mlx_metal_v3/mlx.metallib"
    /usr/bin/lipo "$out/bin/ollama" -verify_arch arm64
    "$out/bin/ollama" --version | grep -F "${version}"
    runHook postInstallCheck
  '';
  meta = {
    description = "Run and serve large language models locally";
    homepage = "https://ollama.com/";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "aarch64-darwin" ];
    mainProgram = "ollama";
  };
}
