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
