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

## Provision a project

Run this in the repository that enables the module. Both commands read
the same version declarations. The first can run before the shell exists.

```sh
nix run .#provision-xcode
nix develop
```

For automatic provisioning, use [the direnv template](../templates/xcode-direnv/.envrc)
as the consumer's `.envrc`. For an existing file, replace `use flake .`
with the template. Pass the same evaluation flags and input overrides to
`nix eval` and `use_my_nix`. If overriding my-nix with a local directory,
set the Bash variable `myNixDir` to that directory so hooks can watch it.
For a fresh repository run `nix flake init -t ~/src/scripts/my-nix#xcode-direnv`,
review the file and run `direnv allow`.

The devShell module generates `myNixDirenv.<system>` without building the
shell. Its Bash function watches project Nix files, runs the current system's
`myDevShell.preShellHooks` in name order, then calls `use flake . "$@"`.
Modules can register a hook under their own name, forward flags with `"$@"`
and use `|| return 1` to stop on failure. The Xcode module registers its
hook only on Apple silicon when enabled. It disables nix-direnv's stale
shell fallback and provisions before Nix tries to realise the bundles.

The app checks both exact Nix paths, tries configured substituters, then
checks matching Xcode apps in `/Applications` and `~/Applications`. It
downloads missing Xcode releases with [xcodes](https://github.com/XcodesOrg/xcodes),
expands the signed XIP in a temporary directory, and checks its recursive
store path before importing it. Keep enough free space for the archive,
expanded app, and Nix copy. Each release has its own path. It never uses
another release to satisfy a pin or changes the global Xcode selection.

### Apple sign-in and recovery

The default and `--non-interactive` modes let xcodes use its existing
session without reading your terminal. If Apple needs authentication,
run this from an interactive terminal in the same project.

```sh
nix run .#provision-xcode -- --authenticate
direnv reload
```

This retries the exact download with interactive Apple Account and 2FA
prompts. xcodes handles credentials and may store them in the macOS
Keychain. Keep credentials out of flakes and `.envrc`. A failed download
can also mean a network or release availability problem. If necessary,
get the matching Apple silicon XIP from [Apple Developer Downloads](https://developer.apple.com/download/all/)
and run `nix run .#provision-xcode -- --xip /path/to/Xcode.xip`.

If Xcode needs first-launch setup, review Apple's terms and the printed
command before running it. First launch can install system components
and accept the license. The hook never runs sudo or accepts terms.
After fixing any prerequisite, repeat provisioning and reload direnv.

### Pin another release

Choose an Xcode release available as `darwin.xcode_<version>_Apple_silicon`
in the consumer's nixpkgs. These pairs have built-in hashes.

| Xcode | Xcode build | `metalVersion` | Metal build | Compiler |
| --- | --- | --- | --- | --- |
| 26.1 | 17B55 | `17.2.54.0` | 17B54 | 32023.830 |
| 26.2 | 17C52 | `17.3.7003.10` | 17C7003j | 32023.864 |

Apple distributes
[Metal separately](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components).
Provisioning runs Apple's component commands under the pinned Xcode,
which can install a system-managed Metal asset. Set `xcode.metalBuild` to
the Apple build ID if needed. Otherwise a new pair requests that Xcode's
default component. Apple controls which builds remain downloadable.

For an unknown pair, the app verifies the mounted asset version and
prints the recursive hash. Review and add `xcode.metalHash` to the project,
then rerun. The shell requires the hash. Provisioning never edits the
flake, accepts a different asset version or replaces a mismatched pin.
Keep the shell profile rooted to avoid repeating imports after garbage
collection. Avoid publishing these local Apple inputs.

## What was verified

Run `python3 -B tests/provision-xcode.py` for offline download and retry tests.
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
