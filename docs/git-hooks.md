# Composable Git hooks

Declare actions under `perSystem.myDevShell.git.hooks.<event>.<name>`.
The DevShell merges contributions from imported modules and the project.
Enter `nix develop` in a trusted checkout to activate the result. With
no actions declared, shell entry leaves Git alone.

For example, a module can contribute a required check.

```nix
{ pkgs, ... }: {
  myDevShell.git.hooks.pre-commit.check-source = {
    order = 100;
    runtimeInputs = [ pkgs.python3 ];
    script = "python3 scripts/check-source.py";
  };
}
```

A project can add a second action and change the order of the first
with the usual Nix priorities.

```nix
{ lib, pkgs, ... }: {
  myDevShell.git.hooks.pre-commit = {
    check-source.order = lib.mkForce 200;
    whitespace = {
      runtimeInputs = [ pkgs.git ];
      script = "git diff --cached --check";
    };
  };
}
```

| Field | Default | Meaning |
| --- | --- | --- |
| `enable` | `true` | Set to false to omit an inherited action |
| `order` | `500` | Lower runs first, ties break by action name |
| `script` | Required | Bash program, run in its own process with strict mode |
| `runtimeInputs` | `[]` | Packages prepended to this action's PATH |
| `failOnError` | `true` | Stop immediately on failure. False reports the failure and continues |

Each action receives Git's original arguments in `"$@"`. The runner
replays stdin separately for pre-push, pre-receive, post-receive,
post-rewrite and reference-transaction. Reserve interactive protocols
such as proc-receive for a single action. Git decides whether an event
can block an operation.

## Git LFS

Set `myDevShell.git.lfs.enable = true` to contribute the four standard
Git LFS actions under the name `lfs`, at order 1000. Put required
pre-push validations before 1000. They receive the same ref updates
as Git LFS and must leave the upload to that final action. Keep any
custom transfer agents available on PATH outside the shell.

## Activation

One relative symlink per event in Git's native hooks directory points
through `../my-nix-hooks` to an immutable Nix bundle. That link in the
common Git directory is an indirect GC root. Hooks work outside the shell.
Linked worktrees share the last activated bundle. Use relative project
paths in scripts so they run against the active checkout. Re-enter the
shell after a declaration changes or run `setup-git-hooks` to reapply
the current shell's bundle. Activation runs independently of overrides
to `myDevShell.shellHooks`.

Activation leaves `core.hooksPath` alone and rejects an incompatible
path or a conflicting hook before installing anything. Unrelated native
hooks stay active. When the LFS integration replaces stock Git LFS hooks,
it saves them in `my-nix-lfs-backup` in the common Git directory.
Disable actions and re-enter the shell before removing the final
declaration to unlink the managed hooks and restore the originals.
The installer only manages its own symlinks.

Run `bash tests/git-hooks.sh` with the flake inputs cached to exercise
merging, activation, failure handling, stdin replay, updates and removal.
