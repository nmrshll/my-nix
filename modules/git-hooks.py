"""Activate an explicitly selected tracked hook directory on dev shell entry."""
import argparse
import os
from pathlib import Path
import subprocess
import sys


def git(*args):
    return subprocess.check_output(['git', *args])


def activate(path, handles_lfs=False):
    root = Path.cwd()
    folder = Path(path)
    if (not folder.parts or folder.is_absolute() or '..' in folder.parts
            or folder.parts[0] in ('.git', '$GIT_DIR') or folder.resolve() != root / folder):
        raise ValueError('Expected a relative, non-symlinked Git hook directory')
    if not folder.is_dir():
        return
    if Path(os.fsdecode(git('rev-parse', '--show-toplevel').strip())).resolve() != root:
        raise ValueError('Run the dev shell from the repository root')
    # A directory-wide hooksPath also runs untracked executables. Require
    # every executable to be a regular hook with the executable bit in Git.
    tracked = set()
    for row in git('ls-files', '--stage', '-z', '--', ':(literal)' + str(folder)).split(b'\0'):
        if row:
            header, name = row.split(b'\t', 1)
            mode, _, stage = header.split()
            if mode == b'100755' and stage == b'0':
                tracked.add(Path(os.fsdecode(name)))
    hooks = set()
    for hook in folder.iterdir():
        if hook.is_symlink():
            raise ValueError(f'Refusing symlinked hook {hook}')
        if hook.is_file() and os.access(hook, os.X_OK):
            if hook not in tracked:
                raise ValueError(f'Untracked executable hook {hook}')
            hooks.add(hook.name)
    if not hooks:
        return

    current = subprocess.run(['git', 'config', '--get', 'core.hooksPath'], capture_output=True)
    if current.returncode == 0:
        if os.fsdecode(current.stdout.rstrip(b'\n')) == str(folder):
            return
        raise ValueError('Existing core.hooksPath would be overridden')
    if current.returncode != 1:
        raise ValueError('Could not determine core.hooksPath')

    native = Path(os.fsdecode(git('rev-parse', '--git-path', 'hooks').strip()))
    if native.is_dir():
        manual = git('lfs', 'update', '--manual').replace(b'\n\t', b'\n') if handles_lfs else b''
        for hook in native.iterdir():
            if hook.name.endswith('.sample') or not hook.is_file() or not os.access(hook, os.X_OK):
                continue
            if hook.name in hooks and not hook.is_symlink():
                contents = hook.read_bytes()
                if contents == (folder / hook.name).read_bytes():
                    continue
                if (contents.startswith(b'#!/bin/sh\n') and contents in manual
                        and contents.endswith(f'git lfs {hook.name} "$@"\n'.encode())):
                    continue
            raise ValueError(f'Integrate the existing hook before switching paths: {hook}')
    git('config', '--local', 'core.hooksPath', str(folder))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--handles-lfs', action='store_true')
    parser.add_argument('path')
    args = parser.parse_args()
    try:
        activate(args.path, args.handles_lfs)
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit(f'my-nix Git hooks: {exc}')
