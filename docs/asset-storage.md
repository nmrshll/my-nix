# Asset storage

Import `modules.asset-storage.default` for Git text validation, LFS with Xet,
managed hooks and storage commands. The module targets one integrated repository.
`game.default` adds game formats. `threeD.default` adds mesh formats.
`game.threeD` and `threeD.game` are aliases for the same combined module.
`threeD.blender` and `threeD.unreal` add format and directory policies to
`threeD.default`. They do not install editors or game engines.

```nix
imports = with inputs.my-nix.modules; [ game.default threeD.blender ];
assetStorage = {
  codeFilter = "demo-code";
  remote = "hf";
  lfs.paths = [ "**/assets/**" "testdata/**" ];
  lfs.extensions = [ "replay" ];
  codeExceptions = [ "testdata/**/*.md" ];
  forbidden.paths = [ "/references/**" ];
};
```

Use root-relative path globs with * for one component and ** for recursive
directories. Bare names match at any depth. Extensions are lowercase without
a dot and match either case. Code exceptions override asset rules. Forbidden
paths and forbidden.sha256 (lowercase LFS object IDs) take precedence.
reservedCodeDirs and reservedCodePaths reject misplaced assets in ordinary Git.
The default maxCodeBytes is 2097152.

From the checkout root enter `nix develop` or run `nix run .#setup-repository`.
Review existing hooks first. Managed hooks use the default Git hooks directory.
Migrate existing filter rules into the policy before running `storage-sync`,
which maintains a marked block in .gitattributes. Stage and commit that file.
Re-enter the shell after policy changes. Run `check-storage` for the index,
`storage-history` for HEAD history and `assets-check` for working files.
Only `assets-fetch` explicitly pulls LFS objects from the configured remote.
Setup neither creates remotes nor pushes. Run `bash /path/to/my-nix/tests/asset-storage.sh`
in the consumer shell for disposable integration tests.

For directory-only storage set `assetStorage.lfs.extensions = lib.mkForce [];`
and list the allowed directories in `assetStorage.lfs.paths`. Known payload
extensions remain reserved by the code validator. Add project-specific patterns
such as `"*.ixpl"` to `reservedCodePaths` for additional case-insensitive
extension guards. Shell and CI tests can
import `storage_policy.py` from `ASSET_STORAGE_POLICY`, the packaged policy
directory. Its `check-tree DIRECTORY` command validates code-only exports.
