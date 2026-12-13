{ lib, stdenv, makeBinaryWrapper, writeShellScript, zed-editor, secretFile ? null }:
let
  launch = writeShellScript "launch-zed" ''
    key_file=${if secretFile == null then ''"$HOME/.config/sops-nix/secrets/openrouter_api_key"'' else lib.escapeShellArg secretFile}
    unset OPENROUTER_API_KEY
    if [[ -s "$key_file" ]]; then
      OPENROUTER_API_KEY=$(<"$key_file")
      export OPENROUTER_API_KEY
    fi
    export LMSTUDIO_API_KEY=ANYTHING
    exec "$@"
  '';
in
stdenv.mkDerivation {
  pname = "zed-with-sops";
  inherit (zed-editor) version meta;
  nativeBuildInputs = [ makeBinaryWrapper ];
  dontUnpack = true;
  dontStrip = true;
  installPhase = ''
    # Zed's CLI resolves the app relative to its physical location.
    mkdir -p "$out/bin"
    cp -R ${zed-editor}/Applications "$out/Applications"
    chmod -R u+w "$out/Applications"
    mac="$out/Applications/Zed.app/Contents/MacOS"
    # Strict bundle verification rejects the external Git symlink.
    git_target=$(readlink "$mac/git")
    unlink "$mac/git"
    makeBinaryWrapper "$git_target" "$mac/git"
    mv "$mac/zed" "$mac/zed-real"
    makeBinaryWrapper ${launch} "$mac/zed" --add-flag "$mac/zed-real"
    ln -s "$mac/cli" "$out/bin/zeditor"
  '';
  postFixup = ''
    /usr/bin/codesign --force --sign - "$out/Applications/Zed.app"
    /usr/bin/codesign --verify --deep --strict "$out/Applications/Zed.app"
  '';
}
