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
VERSIONED = POLICY["versionedAttributes"]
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
# A versioned repository can reserve case-sensitive root directories and
# case-insensitive extensions without adding Git attributes for local files.
local_rules = POLICY["forbidden"]["paths"]
if VERSIONED is not None:
    local_paths = matcher(p for p in local_rules if not p.startswith("*."))
    local_extensions = matcher((p for p in local_rules if p.startswith("*.")), re.I)

    def forbidden(path):
        return local_paths(path) or local_extensions(path)
else:
    forbidden = matcher(local_rules, re.I)


def attributes():
    if VERSIONED is not None:
        raise ValueError("This project maintains .gitattributes directly")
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
    if VERSIONED is not None or code_exception(path):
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
    if payload_extension(path, RESERVED_SUFFIXES) or (VERSIONED is not None and name.name.lower() in RESERVED_SUFFIXES):
        raise ValueError(f"{path}: payload extension outside allowed LFS paths")
    if len(data) > MAX_CODE_BYTES:
        raise ValueError(f"{path}: exceeds the {MAX_CODE_BYTES}-byte code limit")
    if b"\0" in data:
        raise ValueError(f"{path}: binary data belongs under assets/")
    try:
        data.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise ValueError(f"{path}: code/documentation must be UTF-8 text") from exc
    prefix = b"version https://git-lfs.github.com/spec/"
    if data.startswith(prefix if VERSIONED is not None else prefix + b"v1\n"):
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


def validate_blob(path, oid, reader, lfs):
    reader.stdin.write(oid.encode() + b"\n")
    reader.stdin.flush()
    header = reader.stdout.readline().split()
    if len(header) != 3 or header[1] != b"blob":
        raise ValueError(f"{path}: invalid or missing Git blob")
    size = int(header[2])
    limit = (1024 if VERSIONED is not None else 256) if lfs else MAX_CODE_BYTES
    if size > limit:
        raise ValueError(f"{path}: Git blob is {size} bytes; limit is {limit}")
    data = reader.stdout.read(size)
    if len(data) != size or reader.stdout.read(1) != b"\n":
        raise ValueError(f"{path}: truncated Git batch output")
    if lfs:
        check_asset(path, data)
        return data
    check_code(path, data)


def entries(revision=None):
    rows = git("ls-tree", "-rz", revision) if revision else git("ls-files", "--stage", "-z")
    for row in rows.split(b"\0"):
        if not row:
            continue
        header, name = row.split(b"\t", 1)
        mode, middle, last = header.decode().split()
        if mode not in ("100644", "100755") or (middle != "blob" if revision else last != "0"):
            raise ValueError(f"{name!r}: unresolved or not a regular file")
        yield os.fsdecode(name), last if revision else middle


def routed_entries(revision=None, legacy=False):
    if revision and VERSIONED is None:
        for path, oid in entries(revision):
            yield path, oid, is_asset(path)
        return
    files = list(entries(revision))
    if not files:
        return
    source = "--source=" + revision if revision else "--cached"
    names = b"".join(os.fsencode(path) + b"\0" for path, _ in files)
    attrs = ("filter", "text", "diff", "merge", "eol")
    raw = git("check-attr", source, "-z", "--stdin", *attrs, input=names).split(b"\0")
    if len(raw) != len(files) * len(attrs) * 3 + 1:
        raise ValueError("Incomplete Git attributes")
    values = iter(raw)
    for path, oid in files:
        info = {}
        for attr in attrs:
            if next(values) != os.fsencode(path) or next(values) != attr.encode():
                raise ValueError("Unexpected Git attribute order")
            info[attr] = next(values)
        lfs = info["filter"] == b"lfs"
        if VERSIONED is None and lfs != is_asset(path):
            raise ValueError(f"{path}: wrong storage filter")
        if lfs:
            if (info["diff"], info["merge"], info["text"], info["eol"]) != (
                    b"lfs", b"lfs", b"unset", b"unspecified"):
                raise ValueError(f"{path}: incorrect LFS attributes")
        elif not legacy and info["filter"] != FILTER.encode():
            raise ValueError(f"{path}: missing {FILTER} clean filter")
        yield path, oid, lfs


def check_index(verify=False):
    if VERSIONED is None and attributes().encode() not in git("show", ":.gitattributes"):
        raise ValueError("Staged attributes differ from policy; run storage-sync and stage .gitattributes")
    with blob_reader() as reader:
        for path, oid, lfs in routed_entries():
            pointer = validate_blob(path, oid, reader, lfs)
            if verify and pointer is not None:
                verify_asset(path, pointer)


def history(*ranges):
    if git("rev-parse", "--is-shallow-repository").strip() == b"true":
        raise ValueError("Fetch complete history before auditing commits")
    base = VERSIONED and VERSIONED["legacyThrough"]
    legacy = set()
    if base and subprocess.call(["git", "cat-file", "-e", base], stderr=subprocess.DEVNULL) == 0:
        legacy = set(git("rev-list", base).decode().splitlines())
    # Multiple ref updates can share ancestry. Keep each exclusion local
    # to its range, then validate each outgoing commit only once.
    commits = dict.fromkeys(commit for refs in ranges
                            for commit in git("rev-list", *refs).decode().splitlines())
    seen = set()
    with blob_reader() as reader:
        for commit in commits:
            try:
                for path, oid, lfs in routed_entries(commit, commit in legacy):
                    key = (path, oid, lfs)
                    if key not in seen:
                        validate_blob(path, oid, reader, lfs)
                        seen.add(key)
            except ValueError as exc:
                raise ValueError(f"{commit}: {exc}") from exc


def check_push(updates):
    ranges = []
    for line in updates:
        _, local, _, previous = line.split()
        if not all(re.fullmatch(r"[a-f0-9]{40}|[a-f0-9]{64}", oid) for oid in (local, previous)):
            raise ValueError("Malformed pre-push object ID")
        if not local.strip("0"):
            continue
        refs = [git("rev-parse", "--verify", local + "^{commit}").decode().strip()]
        if previous.strip("0") and subprocess.call(
                ["git", "cat-file", "-e", previous], stderr=subprocess.DEVNULL) == 0:
            refs.append("^" + previous)
        ranges.append(refs)
    if ranges:
        history(*ranges)


def clean_driver():
    return shlex.join([sys.executable, sys.argv[0], "clean", "--"]) + " %f"


def config(key):
    result = subprocess.run(["git", "config", "--get", key], stdout=subprocess.PIPE)
    if result.returncode not in (0, 1):
        raise ValueError(f"Cannot read {key}")
    return result.stdout.decode().strip()


XET = {"lfs.customtransfer.xet." + k: v for k, v in
       (("path", "git-xet"), ("args", "transfer"), ("concurrent", "true"))}


def setup():
    git("lfs", "version")
    git("xet", "--version")
    if config(f"filter.{FILTER}.process") or config("lfs.standalonetransferagent"):
        raise ValueError("Review the existing process or standalone transfer override")
    for key, value in XET.items():
        if config(key) not in ("", value):
            raise ValueError(f"Unexpected Xet setting {key}")
    if VERSIONED is None or not all(config("filter.lfs." + k) for k in ("clean", "smudge", "process", "required")):
        git("lfs", "install", "--local", "--skip-repo")
    if VERSIONED is None or not all(config(k) for k in XET):
        git("xet", "install", "--local")
    for key, value in (("lfs.basictransfersonly", "false"), (f"filter.{FILTER}.clean", clean_driver()),
                       (f"filter.{FILTER}.smudge", "cat"), (f"filter.{FILTER}.required", "true")):
        if VERSIONED is None or config(key) != value:
            git("config", "--local", key, value)
    check_setup()


def check_setup():
    if not shutil.which("git-xet"):
        raise ValueError("Missing git-xet")
    required = {
        f"filter.{FILTER}.required": "true", f"filter.{FILTER}.clean": clean_driver(),
        f"filter.{FILTER}.smudge": "cat", f"filter.{FILTER}.process": "",
        "filter.lfs.required": "true", "lfs.basictransfersonly": "false",
        "lfs.standalonetransferagent": "", **XET,
    }
    for key, value in required.items():
        if config(key) != value:
            raise ValueError(f"{key}: rerun setup-repository")
        if VERSIONED is None and value and git("config", "--local", "--get", key).decode().strip() != value:
            raise ValueError(f"{key}: missing local setup")
    for key in ("filter.lfs.clean", "filter.lfs.process", "filter.lfs.smudge"):
        if not config(key) or (VERSIONED is None and not git("config", "--local", "--get", key).strip()):
            raise ValueError(f"{key}: missing filter driver")
    root = Path(os.fsdecode(git("rev-parse", "--git-common-dir").strip())) / "my-nix-hooks"
    hooks = Path(os.fsdecode(git("rev-parse", "--git-path", "hooks").strip()))
    if hooks.resolve() != (root.parent / "hooks").resolve():
        raise ValueError("Review core.hooksPath before enabling managed hooks")
    for event in ("pre-commit", "pre-push", "post-checkout", "post-commit", "post-merge"):
        hook = hooks / event
        if (not hook.is_symlink() or hook.readlink() != Path("../my-nix-hooks") / event
                or not os.access(hook, os.X_OK)):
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
    if command == "history":
        history(args or (["--all"] if VERSIONED is not None else ["HEAD"]))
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
