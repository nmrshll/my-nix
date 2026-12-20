"""Provision the exact inputs of a project's Apple dev shell before it is built."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile


class ProvisionError(Exception):
    pass


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def present(path):
    return path and subprocess.run(
        ["nix-store", "--check-validity", path], stderr=subprocess.DEVNULL
    ).returncode == 0


def restore(path):
    if not path or present(path):
        return bool(path)
    # An output path, never a .drv. Ask configured substituters before Apple.
    return subprocess.run(
        ["nix-store", "--realise", path], stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    ).returncode == 0 and present(path)


def import_bundle(bundle, expected):
    # A renamed app (e.g. Xcode-26.1.app) must still have Nix's fixed name.
    command = ["nix", "store", "add", "--name", Path(expected).name.split("-", 1)[1]]
    if output(*command, "--dry-run", bundle) != expected:
        return False
    if output(*command, bundle) != expected:
        raise ProvisionError(f"{bundle} changed during import. Retry provisioning.")
    return True


def download(args, directory):
    print(f"Downloading Xcode {args.version} from Apple with xcodes…", file=sys.stderr)
    cmd = [args.client, "download", args.version, "--directory", str(directory),
           "--no-aria2", "--no-color"]
    # A direnv hook must never consume the parent terminal's input. xcodes
    # handles its own session, Keychain and two-factor authentication.
    options = {} if args.authenticate else dict(
        stdin=subprocess.DEVNULL, start_new_session=True
    )
    result = subprocess.run(cmd, **options)
    archives = list(directory.glob("*.xip"))
    if result.returncode or len(archives) != 1:
        raise ProvisionError(
            f"xcodes could not download Xcode {args.version}. Check the error above.\n"
            "For Apple sign-in or two-factor authentication, run in a terminal:\n"
            "  nix run .#provision-xcode -- --authenticate\n"
            "Or download the Apple silicon XIP from https://developer.apple.com/download/all/ and run:\n"
            "  nix run .#provision-xcode -- --xip /path/to/Xcode.xip\n"
            "After success, run direnv reload."
        )
    return archives[0]


def provision_xcode(args):
    if restore(args.xcode):
        return
    if not args.xip:
        for folder in (Path("/Applications"), Path.home() / "Applications"):
            for app in folder.glob("Xcode*.app"):
                try:
                    with (app / "Contents/Info.plist").open("rb") as info:
                        version = plistlib.load(info).get("CFBundleShortVersionString")
                except (OSError, plistlib.InvalidFileException):
                    continue
                if version == args.version and import_bundle(app, args.xcode):
                    return

    with tempfile.TemporaryDirectory(prefix="provision-xcode-") as tmp:
        directory = Path(tmp)
        archive = args.xip or download(args, directory)
        print(f"Expanding and checking Xcode {args.version}…", file=sys.stderr)
        subprocess.run(["/usr/bin/xip", "--expand", archive], cwd=directory, check=True)
        apps = list(directory.glob("Xcode*.app"))
        if len(apps) != 1 or not import_bundle(apps[0], args.xcode):
            raise ProvisionError(
                f"Xcode did not match {args.xcode}. Check the release and Apple silicon variant. "
                "Retry with --xip and the matching signed archive."
            )


def installed_metal(args):
    status = subprocess.run(
        ["/usr/bin/xcodebuild", "-showComponent", "MetalToolchain", "-json"],
        stdout=subprocess.PIPE, text=True,
    )
    if status.returncode or not status.stdout.strip():
        return False
    details = json.loads(status.stdout)
    search = details.get("toolchainSearchPath")
    if not search:
        return False
    directory = Path(search)
    bundle = directory / "Metal.xctoolchain"
    if not bundle.is_dir() or not directory.name.startswith(
        f"com.apple.MobileAsset.MetalToolchain-v{args.metal_version}."
    ):
        return False
    if args.build and details.get("buildVersion") != args.build:
        return False
    if not args.metal:
        digest = output("nix", "hash", "path", bundle)
        raise ProvisionError(
            f"Found Metal {args.metal_version} for Xcode {args.version}. "
            "Review this new pin, add it beside metalVersion and rerun:\n"
            f'  metalHash = "{digest}";'
        )
    if not import_bundle(bundle, args.metal):
        raise ProvisionError(f"Metal {args.metal_version} failed its pinned hash check. "
                             "Check xcode.metalHash and the component build.")
    return True


def provision_metal(args):
    if restore(args.metal):
        return
    developer = Path(args.xcode) / "Contents/Developer"
    os.environ["DEVELOPER_DIR"] = str(developer)
    os.environ.pop("SDKROOT", None)
    if installed_metal(args):
        return
    if subprocess.run(["/usr/bin/xcodebuild", "-checkFirstLaunchStatus"]).returncode:
        raise ProvisionError(
            f"Xcode {args.version} needs first-launch setup. Review Apple's license and "
            "complete setup in a terminal before retrying:\n"
            f"  sudo env DEVELOPER_DIR={developer} /usr/bin/xcodebuild -runFirstLaunch"
        )
    cmd = ["/usr/bin/xcodebuild", "-downloadComponent", "MetalToolchain"]
    if args.build:
        cmd.extend(["-buildVersion", args.build])
    print(f"Requesting Metal {args.metal_version} for Xcode {args.version}…", file=sys.stderr)
    if subprocess.run(cmd, stdin=subprocess.DEVNULL).returncode or not installed_metal(args):
        raise ProvisionError(
            f"Apple did not provide the requested Metal {args.metal_version} for "
            f"Xcode {args.version}. Check xcode.metalVersion and xcode.metalBuild with:\n"
            f"  DEVELOPER_DIR={developer} /usr/bin/xcodebuild -showComponent MetalToolchain -json"
        )


def main(pins, argv):
    parser = argparse.ArgumentParser(prog="provision-xcode", description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--non-interactive", action="store_true", help="never prompt (default)")
    mode.add_argument("--authenticate", action="store_true", help="allow xcodes sign-in during download")
    mode.add_argument("--xip", type=Path, help="use a local signed Xcode archive")
    args = parser.parse_args(argv)
    args.version, args.metal_version, args.xcode, args.metal, args.build, args.client = pins
    if args.xip:
        args.xip = args.xip.resolve(strict=True)
    if args.authenticate and not sys.stdin.isatty():
        parser.error("--authenticate requires an interactive terminal")
    if present(args.xcode) and present(args.metal):
        return
    # Serialize Apple session and component operations across project shells.
    cache = Path.home() / "Library/Caches/my-nix"
    cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (cache / "provision-xcode.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        provision_xcode(args)
        provision_metal(args)
    print(f"Ready: Xcode {args.version}, Metal {args.metal_version}", file=sys.stderr)


if __name__ == "__main__":
    try:
        main(sys.argv[1:7], sys.argv[7:])
    except (OSError, ValueError, subprocess.CalledProcessError, ProvisionError) as error:
        sys.exit(f"provision-xcode: {error}")
