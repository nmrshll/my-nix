## Temporary files and cleanup

Keep temporary files, build caches and reproducible downloads under `<repo>/.cache/`. Redirect tools that default to shared caches there when possible.

Whenever a script creates files that can be regenerated, rebuilt or downloaded again unattended, add a corresponding cleanup action to `myDevShell.cleanups` in the same change. Remove only project-owned, recoverable files. Preserve user edits, unsynced assets and anything without a verified restore path.
