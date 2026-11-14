{ pkgs }:
{
  herdr-app = pkgs.callPackage (
    { lib, stdenvNoCC, fetchurl }:

    stdenvNoCC.mkDerivation (finalAttrs: {
      pname = "herdr-app";
      version = "0.1.12";

      src = fetchurl {
        url = "https://releases.herdr.dev/app/${finalAttrs.version}/herdr-app-macos-aarch64.tar.gz";
        hash = "sha256-AGpPaECaeVSNGqbF+Z2okRt9FJEO8qxr0aPc5jTKXQM=";
      };
      sourceRoot = ".";
      dontFixup = true; # Preserve the complete Developer ID signed app bundle.

      installPhase = ''
        runHook preInstall
        mkdir -p "$out/Applications" "$out/bin"
        cp -a Herdr.app "$out/Applications/"
        ln -s "$out/Applications/Herdr.app/Contents/MacOS/Herdr" "$out/bin/herdr-app"
        runHook postInstall
      '';

      doInstallCheck = true;
      installCheckPhase = ''
        runHook preInstallCheck
        app="$out/Applications/Herdr.app"
        test "$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")" = "dev.herdr.app"
        test "$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")" = "${finalAttrs.version}"
        /usr/bin/lipo "$app/Contents/MacOS/Herdr" -verify_arch arm64
        test -f "$app/Contents/Resources/Herdr.icns"
        test -f "$app/Contents/Resources/LICENSE"
        test -f "$app/Contents/Resources/THIRD-PARTY-NOTICES"
        test -x "$out/bin/herdr-app"
        runHook postInstallCheck
      '';

      meta = {
        description = "Desktop app for terminals and coding agents";
        homepage = "https://github.com/herdrdev/herdr-app";
        license = lib.licenses.asl20;
        sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
        platforms = [ "aarch64-darwin" ];
        mainProgram = "herdr-app";
      };
    })
  ) { };

  herdr-core = pkgs.callPackage (
    { lib, stdenvNoCC, fetchurl }:

    stdenvNoCC.mkDerivation (finalAttrs: {
      pname = "herdr-core";
      version = "0.1.17";

      src = fetchurl {
        url = "https://releases.herdr.dev/core/${finalAttrs.version}/herdr-core-macos-aarch64.tar.gz";
        hash = "sha256-ztvU1Nm6E4VYgZjdTTxn0mVEePM63VtkRdTQ652l/PM=";
      };
      sourceRoot = ".";
      dontFixup = true; # Keep the upstream binary and its signature intact.

      installPhase = ''
        runHook preInstall
        install -Dm755 herdr-core "$out/bin/herdr-core"
        ln -s herdr-core "$out/bin/hc"
        install -Dm644 LICENSE "$out/share/licenses/herdr-core/LICENSE"
        install -Dm644 THIRD-PARTY-NOTICES "$out/share/licenses/herdr-core/THIRD-PARTY-NOTICES"
        runHook postInstall
      '';

      doInstallCheck = true;
      installCheckPhase = ''
        runHook preInstallCheck
        test -x "$out/bin/herdr-core"
        test "$(readlink "$out/bin/hc")" = herdr-core
        /usr/bin/lipo "$out/bin/herdr-core" -verify_arch arm64
        runHook postInstallCheck
      '';

      meta = {
        description = "Persistent terminal and coding agent runtime for Herdr";
        homepage = "https://github.com/herdrdev/herdr-core";
        license = lib.licenses.asl20;
        sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
        platforms = [ "aarch64-darwin" ];
        mainProgram = "herdr-core";
      };
    })
  ) { };

  herdr-paddock = pkgs.callPackage (
    { lib, stdenvNoCC, fetchFromGitHub, nodejs }:

    stdenvNoCC.mkDerivation {
      pname = "herdr-paddock";
      version = "0-unstable-2026-11-02";

      src = fetchFromGitHub {
        owner = "choam2426";
        repo = "herdr-paddock";
        rev = "540e3d20d7b960ac325fd5a5401f905b40e93953";
        hash = "sha256-KHDv8e89YcOTm0Uny1tvxnsYjokZdZTZwYBBTRapl4w=";
      };

      nativeCheckInputs = [ nodejs ];
      doCheck = true;
      checkPhase = ''
        runHook preCheck
        node tests/projects.test.mjs
        runHook postCheck
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p "$out/share/herdr-app/mods" "$out/share/licenses/herdr-paddock"
        cp -R mods/paddock "$out/share/herdr-app/mods/"
        cp LICENSE NOTICE "$out/share/licenses/herdr-paddock/"
        runHook postInstall
      '';

      meta = {
        description = "Persistent directory projects sidebar for Herdr desktop";
        homepage = "https://github.com/choam2426/herdr-paddock";
        license = [ lib.licenses.asl20 lib.licenses.isc ];
        platforms = lib.platforms.unix;
      };
    }
  ) { };
}
