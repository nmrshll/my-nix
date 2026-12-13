# Git hooks in the DevShell

By default `myDevShell.git.hooks.path` is `null`. The shell leaves Git
settings alone. Git normally uses its own hooks directory, which you can
inspect with `git rev-parse --git-path hooks`. Leave `core.hooksPath` unset
for that behavior. Git treats a literal `$GIT_DIR` in this setting as a
directory name. The shell never searches for `.githooks`.

## Run tracked hooks directly

In a trusted project, commit executable hooks and opt in under `perSystem`.

```nix
myDevShell.git.hooks.path = ".config/git/hooks";
```

Enter `nix develop` from the checkout root or allow its direnv environment.
The DevShell sets the local `core.hooksPath` once. This happens before
named shell hooks, including when a project uses `lib.mkForce` on
`myDevShell.shellHooks`. No hook files are copied. The setting persists
after the shell exits. Git runs the current checkout's files, so review
changes to these executables before using a new revision.

A missing directory or one without executable hooks is a no-op.
Activation rejects symlinks, untracked executables, a different configured
hook path and custom hooks that would be hidden. Resolve conflicts before
running the setup again. Projects whose hooks already perform the matching
Git LFS operations may set `myDevShell.git.hooks.handlesLfs = true` to
allow the corresponding stock Git LFS hooks to be superseded.

To return to native discovery, remove the opt-in and unset the prior
project value with `git config --local --unset --fixed-value core.hooksPath .config/git/hooks`.
Setting the option to `null` alone leaves existing local choices intact.

Run `bash tests/git-hooks.sh` to test the module in a disposable Git repo
with the pinned Nix dependencies available locally.
