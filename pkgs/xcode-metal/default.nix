{ lib, runCommand, writeShellScript, writeText
, version, metalVersion, pins, env ? { } }:
let
  inherit (pins) xcode;
  metal = if pins.metal == null then
    throw "Run nix run .#provision-xcode to determine xcode.metalHash for Xcode ${version} and Metal ${metalVersion}"
    else pins.metal;
  developer = "${xcode}/Contents/Developer";
  sdk = "${developer}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk";
  clangBin = "${developer}/Toolchains/XcodeDefault.xctoolchain/usr/bin";
  # usr/bin contains Apple dispatchers. Call the versioned payload directly.
  metalBin = "${metal}/usr/metal/current/bin";
  variables = {
    DEVELOPER_DIR = developer;
    SDKROOT = sdk;
    CC = "${clangBin}/clang";
    CXX = "${clangBin}/clang++";
    METAL = "${metalBin}/metal";
    METALLIB = "${metalBin}/metallib";
  } // env;
  setup = writeText "xcode-env" ''
    unset NIX_CFLAGS_COMPILE NIX_CFLAGS_COMPILE_FOR_TARGET CC_FOR_TARGET CXX_FOR_TARGET
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (k: v: "export ${k}=${lib.escapeShellArg v}") variables)}
    export PATH="${metalBin}:${clangBin}:${developer}/usr/bin:$PATH"
  '';
  wrapper = writeShellScript "xcode-tool" ''
    set -eu
    source ${setup}
    case "''${0##*/}" in
      with-xcode)
        export PATH="''${0%/*}:$PATH"
        if [ "$#" -eq 0 ]; then echo "Usage: with-xcode COMMAND [ARG ...]" >&2; exit 2; fi
        exec "$@" ;;
      metal) exec "$METAL" "$@" ;;
      metallib) exec "$METALLIB" "$@" ;;
      xcrun) ${builtins.readFile ./xcrun.sh} ;;
    esac
  '';
in
runCommand "xcode-${version}-metal-${metalVersion}" {
  passthru = { inherit xcode metal developer sdk clangBin metalBin setup; };
  meta = { platforms = [ "aarch64-darwin" ]; license = lib.licenses.unfree; };
} ''
  mkdir -p "$out/bin"
  for tool in with-xcode xcrun metal metallib; do
    ln -s ${wrapper} "$out/bin/$tool"
  done
''
