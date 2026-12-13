# Repository cleanup

Run `nix run .#cleanup` from the repository root. The app and the dev shell's
`cleanup` command share a script generated from `perSystem.myDevShell.cleanups`.
The app does not enter the dev shell. Reference any additional tools explicitly.

```nix
perSystem = { pkgs, ... }: {
  myDevShell.cleanups = {
    generated = { type = "dir"; path = ".cache/generated"; };
    reports.script = "${pkgs.python3}/bin/python3 ${./scripts/clean-reports.py}";
  };
};
```

Use checkout-relative paths. Every action runs in a separate subshell in name
order. Missing paths are harmless. Return a nonzero status to report failure.
Remaining actions still run. Automated callers such as `mkspace` can invoke
all actions without prompting, so only declare unattended cleanup here.

## Shared caches

Running cleanup directly can evict downloads and compiler outputs used by
other projects. The web module contributes npm, npx and the configured
package manager (pnpm, Yarn or Bun). The Rust module contributes Cargo global
GC and Kache when enabled. Cargo uses its normal home, including any exported
`CARGO_HOME`. Kache cleans existing stores at `~/.cache/kache` and, on macOS,
`~/Library/Caches/kache`. An explicit `KACHE_CACHE_DIR` adds a store if it
is distinct. Each store gets one `kache clean --cache --yes` invocation.
Missing stores are skipped. A failure is reported after trying the remaining
stores. Stop related builds and installs before cleanup. Future builds may
need network access.

Use `sharedCache = "name"` on an action that also has a nix-home equivalent.
When mkspace invokes repository apps, it passes the names of the machine-wide
actions in `MKSPACE_GLOBAL_CLEANUPS` separated by colons. A matching action
defers to mkspace. Other actions still run, including local cleanup and
actions for tools missing from the machine-wide registry.

## Python

Import `inputs.my-nix.flakeModules.python` alongside the essentials to add
Python 3, pip and uv to a repository's development shell. Its cleanup app
runs `pip cache purge` and `uv cache clean` unless mkspace handles those
names. Both use the tools' configured cache directories. Local virtual
environments are left in place, but uv environments using symlink link mode
can lose their backing files. Run `bash tests/python-cleanup.sh` to test
against isolated cache directories.
