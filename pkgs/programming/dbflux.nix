{ pkgs, lib }:
let
  version = "0.10.1";
in
(pkgs.lib.darwin.installDmg {
  inherit version;
  url = "https://github.com/0xErwin1/dbflux/releases/download/v${version}/dbflux-macos-arm64.dmg";
  sha256 = "sha256-mFnDY9a4dSZktXXzYy8e0Bdp7iX12nkV4nOhj4zJ3nw=";
  appname = "DBFlux";
  meta = {
    description = "Keyboard-first database client built with Rust and GPUI";
    homepage = "https://github.com/0xErwin1/dbflux";
    license = with lib.licenses; [ mit asl20 ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "dbflux";
  };
}).overrideAttrs (old: {
  installPhase = old.installPhase + ''
    mkdir -p "$out/bin"
    cat > "$out/bin/dbflux" <<EOF
    #!${pkgs.runtimeShell}
    exec "$out/Applications/DBFlux.app/Contents/MacOS/dbflux" "\$@"
    EOF
    chmod +x "$out/bin/dbflux"
  '';
  phases = old.phases ++ [ "installCheckPhase" ];
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    app="$out/Applications/DBFlux.app"
    test -x "$app/Contents/MacOS/dbflux"
    test "$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")" = "dev.iperez.dbflux"
    test "$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")" = "${version}"
    /usr/bin/lipo "$app/Contents/MacOS/dbflux" -verify_arch arm64
    "$SHELL" -n "$out/bin/dbflux"
    runHook postInstallCheck
  '';
})
