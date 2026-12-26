"""Install missing skills and refresh only verified, unedited trees."""

import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import sys
import tempfile


def fingerprint(root):
    """Include empty directories, executable bits and every file. Never follow links."""
    digest = hashlib.sha256()

    def visit(path):
        mode = path.lstat().st_mode
        digest.update(os.fsencode(path.relative_to(root)) + b"\0")
        if stat.S_ISDIR(mode):
            digest.update(b"d")
            for child in sorted(path.iterdir()):
                visit(child)
        elif stat.S_ISREG(mode):
            digest.update(b"x" if mode & 0o111 else b"f")
            with path.open("rb") as stream:
                digest.update(hashlib.file_digest(stream, "sha256").digest())
        else:
            raise ValueError(f"symlink or special file: {path}")

    visit(root)
    return digest.hexdigest()


def remember(record, digest):
    pending = record.with_suffix(".tmp")
    pending.write_text(digest)
    pending.replace(record)


def install(dest, source, record, duplicate, legacy):
    if not (source / "SKILL.md").is_file():
        raise ValueError(f"missing {source}/SKILL.md")
    if dest.is_symlink() or (dest.exists() and not dest.is_dir()):
        return
    if not dest.exists() and duplicate:
        return

    desired = fingerprint(source)
    previous = None
    if dest.exists():
        previous = fingerprint(dest)
        if previous == desired:
            # Adopt matching pre-installer copies without touching their files.
            if not record.exists() or record.read_text() != desired:
                remember(record, desired)
            return
        known = record.read_text() if record.exists() else legacy.get(dest.name)
        if previous != known:
            print(f"ai-skills: preserving modified or unknown skill: {dest}", file=sys.stderr)
            return

    # Stage beside the destination so renames stay on one filesystem.
    tmp = Path(tempfile.mkdtemp(dir=dest.parent, prefix=f".{dest.name}."))
    staged, backup = tmp / "new", tmp / "old"
    try:
        shutil.copytree(source, staged, symlinks=True)
        for path in [staged, *staged.rglob("*")]:
            path.chmod(path.stat().st_mode | stat.S_IWUSR)
        if fingerprint(staged) != desired:
            raise ValueError(f"staging failed for {dest}")
        if previous:
            dest.rename(backup)
        try:
            if previous and fingerprint(backup) != previous:
                raise ValueError(f"skill changed during sync: {dest}")
            staged.rename(dest)
        except BaseException:
            if previous:
                backup.rename(dest)
            raise
        remember(record, desired)
        if previous:
            shutil.rmtree(backup)
    finally:
        # Never discard a backup if restoring it failed.
        if backup.exists():
            print(f"ai-skills: retained backup at {backup}", file=sys.stderr)
        else:
            shutil.rmtree(tmp)


def main(skills, state, sources, legacy, duplicates):
    state.mkdir(exist_ok=True)
    with (state / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for name, source in sources.items():
            try:
                install(skills / name, Path(source), state / name, source in duplicates, legacy)
            except (OSError, ValueError) as error:
                print(f"ai-skills: skipping {name}: {error}", file=sys.stderr)


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]), json.loads(Path(sys.argv[3]).read_text()),
         json.loads(Path(sys.argv[4]).read_text()), set(sys.stdin.read().splitlines()))
