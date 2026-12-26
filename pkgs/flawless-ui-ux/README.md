# Flawless UI/UX

The pinned npm release contains both the skill and the Node CLI. Neither
nixpkgs input currently packages it. The skill patch directs agents to the
development shell and keeps generated reports in the project cache.

For upgrades, unpack the verified release under the repository's `.cache/`.
Generate `package-lock.json` there with `npm install --package-lock-only
--ignore-scripts --no-audit --no-fund` using a project-local npm cache.
Copy the lock here, update the version and hashes (use `prefetch-npm-deps
package-lock.json` for the dependencies), review the skill instructions
and patch, then build and check the installed CLI.
