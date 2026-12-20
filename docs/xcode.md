# Project-local Xcode and Metal

Use the module in an Apple silicon macOS project that needs Apple tools.
Projects using only Nix Clang can keep their existing dev shell.
The module has no effect on Linux or Intel Macs.

```nix
imports = builtins.attrValues inputs.my-nix.flakeModuleGroups.essentials ++ [
  inputs.my-nix.flakeModules.xcode
];

perSystem = { system, lib, ... }: lib.optionalAttrs (system == "aarch64-darwin") {
  xcode = {
    enable = true;
    version = "26.1";
    metalVersion = "17.2.54.0";
    env.MACOSX_DEPLOYMENT_TARGET = "14.0"; # optional project setting
  };
  myDevShell.toolchain = "nixpkgs";
};
```

With `"nixpkgs"` (the Rust module's default), ordinary C/C++ builds keep
Nix Clang and its SDK. Use `with-xcode swiftc ...`, `with-xcode cargo build`,
`metal`, `metallib` or `xcrun` for Apple commands. With `"xcode"` the same
Apple environment applies to the whole shell. Without the module, selecting
`"xcode"` retains the previous system Xcode behavior.

Both modes set `DEVELOPER_DIR`, `SDKROOT`, `CC`, `CXX`, `METAL`, `METALLIB`
and the tool search path for Apple commands. Use `xcode.env` for additional
variables or to override defaults. Values are literal strings stored in Nix,
so keep secrets out. For a tool that reads a variable in the parent Nix
shell, use e.g. `myDevShell.env.METAL = "${pkgs.own.xcode-metal}/bin/metal";`
with `pkgs` in the perSystem arguments. The wrapper selects the Apple SDK
only for that process.

## Import the two Apple bundles once

Use an already initialized Xcode or obtain the matching Apple silicon release
from [Apple Developer Downloads](https://developer.apple.com/download/all/).
Use the app name `Xcode.app` in any directory. The pinned nixpkgs
`darwin.xcode_26_1_Apple_silicon` checks its recursive hash.
Apple distributes the [Metal toolchain separately](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components).
Install it in Xcode's Components settings if missing. Use a normal terminal
outside the project shell to import the two directories.

```sh
(
  set -eu
  app=/Applications/Xcode.app
  export DEVELOPER_DIR="$app/Contents/Developer"
  unset SDKROOT
  /usr/bin/xcodebuild -version
  metal=$(/usr/bin/xcrun --no-cache -sdk macosx -f metal)
  bundle=${metal%/usr/bin/metal}
  case "$bundle" in
    */Metal.xctoolchain) ;;
    *) echo "Expected the downloaded Metal toolchain, got $metal" >&2; exit 1 ;;
  esac
  printf '%s\n' "$bundle"
  nix-store --add-fixed --recursive sha256 "$app"
  nix-store --add-fixed --recursive sha256 "$bundle"
)
```

Check the version in the MobileAsset directory name. For another pair,
select an Xcode release available as `darwin.xcode_<version>_Apple_silicon`
in the project's nixpkgs, set both version strings, and supply
`xcode.metalHash` from `nix hash path "$bundle"` on the intended toolchain.
The hash pins the bytes. A custom version label alone cannot verify them.
The tested pair is Xcode 26.1 (17B55) and Metal asset 17.2.54.0
(compiler 32023.830). Keep the shell profile rooted or repeat the import
after garbage collection. Avoid publishing these local Apple inputs.

## What was verified

Run `bash tests/xcode.sh` in my-nix for both modes. The test checks path
selection, environment isolation, C++ compilation and linking, and a real
Metal shader compiled to AIR and linked into a metallib.

Apple's xcrun found the system-mounted Metal asset even when DEVELOPER_DIR
pointed to the store. The module handles bare and macOS SDK invocations of
`xcrun metal` and `xcrun metallib`, including `--find`. Other requests go to
Apple's xcrun. Absolute calls to `/usr/bin/xcrun`, other SDKs, the Xcode GUI
and Xcode-internal build actions may still use host components. First launch,
licensing, signing, devices and simulators remain macOS responsibilities.
The module never runs sudo, switches the system Xcode or replaces an app.

For the earlier XIP, store and global installers see the comments in
[libs-pkgs.nix](../pkgs/libs-pkgs.nix). The Xcode 16 experiments in nix-home
(15ebd8a through 22807db) tried xcode-install and the nixpkgs app, then
removed them. No exact failure was preserved. Enabling unfree packages
alone cannot supply a missing Apple bundle. The later activation and
session-variable attempts are annotated in nix-home's `features/cli/cli-tools.p.nix`.
