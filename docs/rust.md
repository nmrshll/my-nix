# Rust development shells

The `rust` module supplies the base skill installer. For GPUI applications
enable [shared UI guidance](ai-skills.md), `gpui` and `gpui-async` at the
flake level. This replaces the standalone `gpui` import.

```nix
imports = [ inputs.my-nix.modules.rust.gpui ];
```

Use `modules.rust.default` for the base Rust toolchain. The existing
`flakeModules.rust` import with `rust.gpui.enable = true;` is equivalent
to `modules.rust.gpui`. Cargo dependencies remain unchanged.
Existing local skill copies remain in place when a declaration is removed.

Projects that import the Rust flake module get Kache by default. Set
`perSystem.rust.kache.enable = false;` in a consumer flake to disable it.
Kache shares compiler artifacts across worktrees through
`~/.cache/kache`, using its automatic storage budget. Keep each worktree's
Cargo `target/` directory separate. Kache can share disk blocks when the store
and target directories are on the same filesystem and it supports cloning.
Set `KACHE_CACHE_DIR` before entering the shell to use another volume.

Use `perSystem.rust.kache.incrementalCrates = [ "my_app" "my_cli" ];`
to keep local incremental compilation for selected crates. Use rustc names
with underscores. Kache still caches dependencies. An empty list or disabled
Kache leaves `KACHE_INCREMENTAL_CRATES` unset by the module.

For macOS binaries that link temporary native archives, also set
`split-debuginfo = "packed"` in the corresponding Cargo dev package profile.
Rust can then collect debug symbols before removing the temporary files.

Blaze is opt-in. Set `perSystem.rust.blaze.enable = true;` in a consumer
flake to add Blaze on Apple silicon macOS. With both tools enabled, Kache's
Cargo shim routes eligible local commands to Blaze. With Kache disabled,
run `blaze build` directly. Nix supplies Blaze's matching nightly and
standard library sources to the Blaze launchers.
Update the Blaze release and its nightly together using the upstream
`harness/toolchain` pin. The project shell and Crane select their Rust
toolchain independently. Blaze
keeps a separate cache for the workspace code it compiles. Kache still
caches compatible compiler invocations such as dependency builds. Release
builds and CI use Cargo. Crane uses the project's selected Rust toolchain.

Use `KACHE_BLAZE=0 cargo build` to build with Cargo while retaining Kache.
Use `kache doctor` to inspect the setup and `kache stats` to inspect cache
activity. Kache's budget applies to its artifact store. Large worktrees can
still use additional disk space for active targets and Blaze's cache.

## Debug files on macOS

The Rust module runs `disable-gatekeeper` on dev-shell entry, including
direnv activation and reload. It recursively removes only the
`com.apple.quarantine` attribute under the workspace's `target/debug`.
It uses `CARGO_TARGET_DIR` or `CARGO_BUILD_TARGET_DIR` when set, skips a
debug directory that has yet to be built, and operates on symlinks
themselves.

Run `disable-gatekeeper` again after a build to handle newly created
files. For a target-triple build or a custom path, pass the debug
directory explicitly, for example
`disable-gatekeeper target/aarch64-apple-darwin/debug`.
