"""Link generated hooks into Git's shared hooks directory. Never change hooksPath."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def git(*args):
    return subprocess.check_output(['git', *args])


def managed(link, root):
    return link.is_symlink() and link.readlink() == Path('..') / root.name / link.name


def activate(bundle, lfs):
    if Path(os.fsdecode(git('rev-parse', '--show-toplevel').strip())).resolve() != Path.cwd():
        raise ValueError('Enter the dev shell from the repository root')
    common = Path(os.fsdecode(git('rev-parse', '--git-common-dir').strip())).resolve()
    native = common / 'hooks'
    root = common / 'my-nix-hooks'
    backup = common / 'my-nix-lfs-backup'
    active = Path(os.fsdecode(git('rev-parse', '--git-path', 'hooks').strip())).resolve()
    if active != native or native.is_symlink() or backup.is_symlink():
        raise ValueError('Review core.hooksPath or symlinked hook directories before activation')
    if root.is_symlink():
        target = root.readlink()
        if target.parent != bundle.parent or not target.name.endswith('-my-nix-git-hooks'):
            raise ValueError(f'Unrecognized GC root {root}')
    elif root.exists():
        raise ValueError(f'Cannot replace {root}')

    events = {p.name for p in bundle.iterdir()}
    owned = {p.name for p in native.iterdir() if managed(p, root)} if native.exists() else set()
    if not events and not owned and not root.is_symlink():
        return
    # Check every collision before changing any link. Only a stock LFS hook
    # with a corresponding generated LFS action can be displaced.
    stock = set()
    for event in events - owned:
        dest = native / event
        if not dest.is_symlink() and not dest.exists():
            continue
        if event in lfs and dest.is_file() and not dest.is_symlink():
            data = dest.read_bytes()
            manual = git('lfs', 'update', '--manual').replace(b'\n\t', b'\n')
            if (data.startswith(b'#!/bin/sh\n') and data in manual
                    and data.endswith(f'git lfs {event} "$@"\n'.encode())
                    and not os.path.lexists(backup / event)):
                stock.add(event)
                continue
        raise ValueError(f'Integrate the existing hook before setup: {dest}')

    native.mkdir(exist_ok=True)
    if stock:
        backup.mkdir(exist_ok=True)
    if events and (not root.is_symlink() or root.readlink() != bundle):
        subprocess.run(['nix-store', '--realise', str(bundle), '--add-root', str(root), '--indirect'],
                       stdout=subprocess.DEVNULL, check=True)
    for event in sorted(events - owned):
        dest = native / event
        with tempfile.TemporaryDirectory(dir=native) as tmp:
            link = Path(tmp) / event
            link.symlink_to(Path('..') / root.name / event)
            if event in stock:
                dest.rename(backup / event)
            link.replace(dest)
    for event in sorted(owned - events):
        dest = native / event
        saved = backup / event
        if saved.is_file() and not saved.is_symlink():
            saved.replace(dest)
        else:
            dest.unlink()
    if not events and root.is_symlink():
        root.unlink()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('bundle', type=Path)
    parser.add_argument('--lfs', action='append', default=[])
    args = parser.parse_args()
    try:
        activate(args.bundle, args.lfs)
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit(f'my-nix Git hooks: {exc}')
