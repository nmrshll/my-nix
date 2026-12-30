"""Enforce a Nix-declared policy on ordinary Git blobs and LFS pointers."""
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shlex
import shutil
import subprocess
import sys

POLICY = json.loads(Path(__file__).with_name("policy.json").read_text())
FILTER = POLICY["codeFilter"]
MAX_CODE_BYTES = POLICY["maxCodeBytes"]
PAYLOAD_SUFFIXES = {"." + ext for ext in POLICY["lfs"]["extensions"]}
PAYLOAD_DIRS = set(POLICY["reservedCodeDirs"])
BLOCKED = {b"oid sha256:" + digest.encode() for digest in POLICY["forbidden"]["sha256"]}
START = "# my-nix asset-storage: begin"
END = "# my-nix asset-storage: end"


def matcher(paths, flags=0):
    # Restricted path globs shared with .gitattributes. "*" spans one component.
    patterns = []
    for path in paths:
        if not re.fullmatch(r"[a-zA-Z0-9_./*+-]+", path):
            raise ValueError(f"Unsupported storage pattern: {path}")
        parts = path.lstrip("/").split("/")
        if any("**" in p and p != "**" for p in parts):
            raise ValueError(f"Invalid recursive glob: {path}")
        prefix = "(?:[^/]+/)*" if "/" not in path else ""
        for part in parts[:-1]:
            prefix += "(?:[^/]+/)*" if part == "**" else re.escape(part).replace(r"\*", "[^/]*") + "/"
        patterns.append(prefix + (".*" if parts[-1] == "**" else re.escape(parts[-1]).replace(r"\*", "[^/]*")))
    return re.compile("|".join(patterns) or "(?!)", flags).fullmatch


# Extension guards are case-insensitive. Other path rules follow Git casing.
RESERVED_SUFFIXES = {p[1:] for p in POLICY["reservedCodePaths"] if re.fullmatch(r"\*\.[a-z0-9]+", p)}
reserved_code_path = matcher(p for p in POLICY["reservedCodePaths"] if not (p.startswith("*.") and p[1:] in RESERVED_SUFFIXES))
asset_path = matcher(POLICY["lfs"]["paths"])
code_exception = matcher(POLICY["codeExceptions"])
forbidden = matcher(POLICY["forbidden"]["paths"], re.I)


def attributes():
    lines = [START, f"* text=auto eol=lf filter={FILTER}"]
    paths = list(POLICY["lfs"]["paths"])
    for suffix in sorted(PAYLOAD_SUFFIXES):
        paths.append("*" + "".join(f"[{c}{c.upper()}]" if c.isalpha() else c for c in suffix))
    if ".so" in PAYLOAD_SUFFIXES:
        paths.append("*.so.*")
    lines.extend(f"{p} filter=lfs diff=lfs merge=lfs -text !eol" for p in paths)
    lines.extend(f"{p} text=auto eol=lf filter={FILTER} !diff !merge" for p in POLICY["codeExceptions"])
    lines.extend(f"{p} filter={FILTER} -diff -merge -text !eol" for p in POLICY["forbidden"]["paths"])
    return "\n".join([*lines, END]) + "\n"


def synchronize():
    path = Path(".gitattributes")
    if path.is_symlink():
        raise ValueError("Refusing to overwrite symlink")
    old = path.read_text() if path.exists() else ""
    if START in old or END in old:
        if old.count(START) != 1 or old.count(END) != 1 or old.index(END) < old.index(START):
            raise ValueError("Malformed storage markers")
        old = old[:old.index(START)] + attributes() + old.split(END)[1].removeprefix("\n")
    else:
        if "filter=" in old:
            raise ValueError("Review existing filters before adopting storage-sync")
        old = attributes() + old
    path.write_text(old)


def payload_extension(path, extensions):
    name = PurePosixPath(path)
    return (name.suffix.lower() in extensions
            or (".so" in extensions and ".so." in name.name.lower()))


def is_asset(path):
    if code_exception(path):
        return False
    return bool(asset_path(path) or payload_extension(path, PAYLOAD_SUFFIXES))


POINTER = re.compile(rb"version https://git-lfs.github.com/spec/v1\noid sha256:[0-9a-f]{64}\nsize [0-9]+\n")


def git(*args, input=None):
    return subprocess.check_output(["git", *args], input=input)


def check_code(path, data):
    name = PurePosixPath(path)
    if (forbidden(path) or is_asset(path) or reserved_code_path(path)
            or any(part.lower() in PAYLOAD_DIRS for part in name.parts)):
        raise ValueError(f"{path}: asset/build/cache directory is not allowed in code Git")
    if payload_extension(path, RESERVED_SUFFIXES):
        raise ValueError(f"{path}: payload extension outside allowed LFS paths")
    if len(data) > MAX_CODE_BYTES:
        raise ValueError(f"{path}: exceeds the {MAX_CODE_BYTES}-byte code limit")
    if b"\0" in data:
        raise ValueError(f"{path}: binary data belongs under assets/")
    try:
        data.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise ValueError(f"{path}: code/documentation must be UTF-8 text") from exc
    if data.startswith(b"version https://git-lfs.github.com/spec/v1\n"):
        raise ValueError(f"{path}: LFS pointers belong under assets/")


def check_asset(path, data):
    if forbidden(path) or BLOCKED.intersection(data.splitlines()):
        raise ValueError(f"{path}: restricted files must stay local")
    # Git LFS specifies that an empty file is its own empty pointer.
    # This contains no payload bytes and must still have filter=lfs attributes.
    if data and not POINTER.fullmatch(data):
        raise ValueError(f"{path}: asset Git object is not a canonical LFS pointer; run setup and git add --renormalize")


@contextmanager
def blob_reader():
    # One bounded streaming process, rather than two Git launches per asset.
    process = subprocess.Popen(["git", "cat-file", "--batch"], stdin=subprocess.PIPE,
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    try:
        yield process
    finally:
        process.stdin.close()
        process.stdout.close()
        if process.poll() is None:
            process.terminate()
        process.wait()


def validate_blob(path, oid, reader):
    reader.stdin.write(oid.encode() + b"\n")
    reader.stdin.flush()
    header = reader.stdout.readline().split()
    if len(header) != 3 or header[1] != b"blob":
        raise ValueError(f"{path}: invalid or missing Git blob")
    size = int(header[2])
    limit = 256 if is_asset(path) else MAX_CODE_BYTES
    if size > limit:
        raise ValueError(f"{path}: Git blob is {size} bytes; limit is {limit}")
    data = reader.stdout.read(size)
    if len(data) != size or reader.stdout.read(1) != b"\n":
        raise ValueError(f"{path}: truncated Git batch output")
    if is_asset(path):
        check_asset(path, data)
        return data
    check_code(path, data)


def check_index(verify=False):
    if attributes().encode() not in git("show", ":.gitattributes"):
        raise ValueError("Staged attributes differ from policy; run storage-sync and stage .gitattributes")
    paths = []
    with blob_reader() as reader:
        for entry in git("ls-files", "--stage", "-z").split(b"\0"):
            if not entry:
                continue
            header, path_bytes = entry.split(b"\t", 1)
            permissions, oid, stage = header.decode().split()
            path = os.fsdecode(path_bytes)
            if stage != "0" or permissions not in {"100644", "100755"}:
                raise ValueError(f"{path}: unresolved, symlink or nested repository entry is not allowed")
            pointer = validate_blob(path, oid, reader)
            if verify and pointer is not None:
                verify_asset(path, pointer)
            paths.append(path)
    if paths:
        raw = git("check-attr", "--cached", "-z", "--stdin", "filter",
                  input=b"\0".join(os.fsencode(p) for p in paths) + b"\0").split(b"\0")
        for i in range(0, len(raw) - 1, 3):
            path, _, value = raw[i:i + 3]
            path = os.fsdecode(path)
            expected = b"lfs" if is_asset(path) else FILTER.encode()
            if value != expected:
                raise ValueError(f"{path}: expected filter={expected.decode()}, found {value.decode()}")
        asset_paths = [p for p in paths if is_asset(p)]
        if asset_paths:
            raw = git("check-attr", "--cached", "-z", "--stdin", "text", "diff", "merge", "eol",
                      input=b"\0".join(os.fsencode(p) for p in asset_paths) + b"\0").split(b"\0")
            for i in range(0, len(raw) - 1, 3):
                path, attr, value = raw[i:i + 3]
                expected = {b"text": b"unset", b"eol": b"unspecified"}.get(attr, b"lfs")
                if value != expected:
                    raise ValueError(f"{os.fsdecode(path)}: incorrect asset {attr.decode()} attribute")


def check_push_with_reader(reader, updates):
    # Validate all newly reachable commits, including files deleted later.
    # A new remote branch checks its entire reachable history.
    seen = set()
    for line in updates:
        _, local_oid, _, remote_oid = line.split()
        if set(local_oid) == {"0"}:
            continue
        revisions = [local_oid]
        if set(remote_oid) != {"0"}:
            exists = subprocess.run(["git", "cat-file", "-e", remote_oid],
                                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if exists.returncode == 0:
                revisions.append("^" + remote_oid)
        for commit in git("rev-list", *revisions).decode().splitlines():
            for entry in git("ls-tree", "-rz", commit).split(b"\0"):
                if not entry:
                    continue
                header, path = entry.split(b"\t", 1)
                permissions, kind, oid = header.decode().split()
                if permissions not in {"100644", "100755"} or kind != "blob":
                    raise ValueError(f"{os.fsdecode(path)}: unsupported Git tree entry")
                key = (os.fsdecode(path), oid)
                if key not in seen:
                    validate_blob(*key, reader)
                    seen.add(key)


def check_push(updates):
    with blob_reader() as reader:
        check_push_with_reader(reader, updates)


def clean_driver():
    return shlex.join([sys.executable, sys.argv[0], "clean", "--"]) + " %f"


def setup():
    git("lfs", "install", "--local", "--skip-repo")
    git("xet", "install", "--local")
    for key, value in (("lfs.basictransfersonly", "false"), (f"filter.{FILTER}.clean", clean_driver()),
                       (f"filter.{FILTER}.smudge", "cat"), (f"filter.{FILTER}.required", "true")):
        git("config", "--local", key, value)


def check_setup():
    if not shutil.which("git-xet"):
        raise ValueError("Missing git-xet")
    required = {
        f"filter.{FILTER}.required": "true", f"filter.{FILTER}.clean": clean_driver(),
        "filter.lfs.required": "true", "lfs.customtransfer.xet.path": "git-xet",
        "lfs.customtransfer.xet.args": "transfer", "lfs.basictransfersonly": "false",
    }
    for key, value in required.items():
        if git("config", "--local", "--get", key).decode().strip() != value:
            raise ValueError(f"{key}: rerun setup-repository")
    for key in ("filter.lfs.clean", "filter.lfs.process"):
        if not git("config", "--local", "--get", key).strip():
            raise ValueError(f"{key}: missing filter driver")
    root = Path(os.fsdecode(git("rev-parse", "--git-common-dir").strip())) / "my-nix-hooks"
    hooks = Path(os.fsdecode(git("rev-parse", "--git-path", "hooks").strip()))
    for event in ("pre-commit", "pre-push"):
        hook = hooks / event
        if not hook.is_symlink() or not os.access(hook, os.X_OK) or not hook.samefile(root / event):
            raise ValueError(f"Missing managed {event} hook")


def verify_asset(path, pointer):
    file = Path(path)
    if file.is_symlink() or not file.is_file():
        raise ValueError(f"Missing asset: {path}")
    with file.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    size = file.stat().st_size
    expected = (f"version https://git-lfs.github.com/spec/v1\noid sha256:{digest}\n"
                f"size {size}\n").encode() if size else b""
    if pointer != expected:
        raise ValueError(f"Asset differs from index: {path}")


def main(command, *args):
    if command == "check-tree":
        root = Path(*args)
        if len(args) != 1 or attributes() not in (root / ".gitattributes").read_text():
            raise ValueError("Invalid source tree or storage attributes")
        for path in root.rglob("*"):
            if path.is_symlink():
                raise ValueError(f"{path}: source symlink")
            if path.is_file():
                with path.open("rb") as stream:
                    check_code(path.relative_to(root).as_posix(), stream.read(MAX_CODE_BYTES + 1))
        return
    if command != "clean" and args:
        raise ValueError(f"{command} does not accept additional arguments")
    if command == "clean":
        data = sys.stdin.buffer.read(MAX_CODE_BYTES + 1)
        check_code(args[-1], data)
        sys.stdout.buffer.write(data)
    elif command == "index":
        check_index()
    elif command == "updates":
        check_push(sys.stdin)
    elif command == "setup":
        setup()
    elif command == "sync":
        synchronize()
    elif command == "history":
        tip = git("rev-parse", "--verify", "HEAD").decode().strip()
        check_push([f"HEAD {tip} - 0"])
    elif command in ("check", "push", "fetch", "verify"):
        check_setup()
        check_index(verify=command == "verify")
        if command == "push":
            check_push(sys.stdin)
        if command == "fetch":
            subprocess.run(["git", "lfs", "pull", POLICY["remote"]], check=True)
            check_index(verify=True)
    else:
        raise ValueError(command)


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Storage policy: {exc}")
