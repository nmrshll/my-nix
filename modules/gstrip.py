"""Remove AI attribution without checking out or replaying commits."""
import argparse
import os
import re
import subprocess
import sys

ATTRIBUTION = re.compile(
    rb"^(?:\xf0\x9f\xa4\x96 Generated with .+|"
    rb"Co-Authored-By:[^\n]*<(?:no-?reply@(?:anthropic|freebuff|codebuff|openai)\.com"
    rb"|(?:copilot|copilot-swe-agent)(?:\[bot\])?@users\.noreply\.github\.com)>)"
    rb"[ \t\r]*(?:\n|$)", re.MULTILINE | re.IGNORECASE,
)


def clean(message):
    result, count = ATTRIBUTION.subn(b"", message)
    if not count:
        return message
    return result.rstrip(b"\r\n") + b"\n" if result else b""


def git(*args, data=None):
    return subprocess.check_output(["git", *args], input=data).strip()


def commits(revision):
    # Parents must be mapped before their children, including merged branches.
    ids = git("rev-list", "--reverse", "--topo-order", revision).splitlines()
    with subprocess.Popen(["git", "cat-file", "--batch"], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as reader:
        try:
            for oid in ids:
                reader.stdin.write(oid + b"\n")
                reader.stdin.flush()
                actual, kind, size = reader.stdout.readline().split()
                raw = reader.stdout.read(int(size))
                if actual != oid or kind != b"commit" or reader.stdout.read(1) != b"\n":
                    sys.exit("gstrip: invalid commit data")
                yield oid, raw.split(b"\n\n", 1)
        finally:
            reader.stdin.close()


def main():
    parser = argparse.ArgumentParser(prog="gstrip", description=__doc__, allow_abbrev=False)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--all", action="store_true", help="include published history and the root")
    mode.add_argument("--check", action="store_true", help="list matches across the branch without writing")
    args = parser.parse_args()
    os.environ["GIT_NO_REPLACE_OBJECTS"] = "1"
    branch = git("symbolic-ref", "HEAD")
    tip = git("rev-parse", "--verify", branch)
    if git("rev-parse", "--is-shallow-repository") == b"true":
        sys.exit("gstrip: fetch full history first")
    upstream = git("for-each-ref", "--format=%(upstream)", branch).splitlines()
    base = None
    if upstream:
        base = git("rev-parse", "--verify", upstream[0])
    if not args.all and not args.check:
        if not base:
            sys.exit("gstrip: configure an upstream first")
        if subprocess.call(["git", "merge-base", "--is-ancestor", base, tip]):
            sys.exit("gstrip: branch is behind or diverged from upstream")
    ahead = base + b".." + tip if base else None
    local = set(git("rev-list", ahead).splitlines()) if args.check and ahead else set()
    changed = {}
    matches = unpushed = 0
    for oid, (header, message) in commits(tip if args.all or args.check else ahead):
        updated = clean(message)
        if updated != message:
            matches += 1
            if args.check:
                unpushed += oid in local
                subject = message.partition(b"\n")[0].decode(errors="replace")
                print(oid[:12].decode(), subject)
        if args.check:
            continue
        parents = re.sub(rb"^parent ([0-9a-f]+)$",
                         lambda m: b"parent " + changed.get(m[1], m[1]), header, flags=re.M)
        if parents == header and updated == message:
            continue
        if re.search(rb"^(?:gpgsig(?:-sha256)?|mergetag) ", header, re.M):
            sys.exit(f"gstrip: refusing to invalidate signature in {oid.decode()}")
        # Keep the exact tree, identities, timestamps and other headers.
        changed[oid] = git("hash-object", "-t", "commit", "-w", "--stdin",
                           data=parents + b"\n\n" + updated)

    print(f"{matches} matching commits")
    if args.check and base:
        print(f"{unpushed} unpushed relative to {upstream[0].decode()}")
    if not changed:
        return
    new = changed[tip]
    if git("rev-parse", tip + b"^{tree}") != git("rev-parse", new + b"^{tree}"):
        sys.exit("gstrip: tree mismatch")
    backup = b"refs/gstrip/backups/" + tip
    # Create the backup and advance only this branch in one transaction.
    transaction = b"update " + backup + b" " + tip + b"\n"
    transaction += b"update " + branch + b" " + new + b" " + tip + b"\n"
    git("update-ref", "-m", "gstrip: remove AI attribution", "--stdin", data=transaction)
    print(f"Updated {branch.decode()}, backup at {backup.decode()}")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
