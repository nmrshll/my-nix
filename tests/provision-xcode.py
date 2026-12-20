"""Offline checks for cold stores, Apple authentication and version isolation."""
import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "pkgs/xcode-metal"))
import provision as p


class ProvisionTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        home = Path(tmp.name)
        self.enterContext(patch.object(Path, "home", return_value=home))
        self.enterContext(patch.object(Path, "glob", autospec=True, side_effect=self.local_glob))
        self.enterContext(patch.dict(p.os.environ, HOME=str(home), SDKROOT="wrong"))
        self.enterContext(contextlib.redirect_stderr(io.StringIO()))
        self.enterContext(patch.object(p.sys.stdin, "isatty", return_value=True))
        self.run_cmd = self.enterContext(patch.object(p.subprocess, "run", side_effect=self.command))
        self.enterContext(patch.object(p, "output", side_effect=self.output))
        self.pins = ["26.2", "17.3.1.0", "/nix/store/new-Xcode.app",
                     "/nix/store/new-Metal.xctoolchain", "17C1", "/bin/xcodes"]
        self.store = {"/nix/store/old-Xcode.app", "/nix/store/old-Metal.xctoolchain"}
        self.mounted = home / "com.apple.MobileAsset.MetalToolchain-v17.3.1.0.abc"
        self.downloaded = False
        self.xcode_path = self.pins[2]
        self.metal_path = self.pins[3]
        self.local = []

    def local_glob(self, path, pattern):
        if path.name == "Applications":
            return self.local
        return original_glob(path, pattern)

    def output(self, *args):
        if args[:2] == ("nix", "hash"):
            return "sha256-example"
        self.assertEqual(args[:4], ("nix", "store", "add", "--name"))
        dest = self.xcode_path if args[4] == "Xcode.app" else self.metal_path
        if "--dry-run" not in args:
            self.store.add(dest)
        return dest

    def command(self, cmd, **opts):
        rc, data = 0, ""
        if cmd[0] == "nix-store":
            rc = int(cmd[-1] not in self.store)
        elif cmd[0] == self.pins[-1]:
            self.assertEqual(cmd[1:3], ["download", "26.2"])
            if opts.get("stdin") == p.subprocess.DEVNULL:
                self.assertTrue(opts["start_new_session"])
                rc = 1  # Apple needs a two-factor code.
            else:
                (Path(cmd[cmd.index("--directory") + 1]) / "release.xip").touch()
        elif cmd[0] == "/usr/bin/xip":
            (opts["cwd"] / "Xcode.app").mkdir()
        elif cmd[0] == "/usr/bin/xcodebuild":
            self.assertEqual(p.os.environ["DEVELOPER_DIR"], self.pins[2] + "/Contents/Developer")
            self.assertNotIn("SDKROOT", p.os.environ)
            if cmd[1] == "-showComponent":
                data = p.json.dumps({"toolchainSearchPath": str(self.mounted), "buildVersion": "17C1"})
            elif cmd[1] == "-downloadComponent":
                self.assertEqual(cmd[2:], ["MetalToolchain", "-buildVersion", "17C1"])
                (self.mounted / "Metal.xctoolchain").mkdir(parents=True)
                self.downloaded = True
            else:
                self.assertEqual(cmd[1], "-checkFirstLaunchStatus")
        else:
            self.fail(cmd)
        return p.subprocess.CompletedProcess(cmd, rc, stdout=data)

    def test_different_version_authenticate_retry_then_hot_store(self):
        with self.assertRaisesRegex(p.ProvisionError, "nix run .#provision-xcode -- --authenticate"):
            p.main(self.pins, ["--non-interactive"])
        p.main(self.pins, ["--authenticate"])
        self.assertTrue(self.downloaded)
        self.assertEqual(len(self.store), 4)
        self.run_cmd.reset_mock()
        p.main(self.pins, [])
        self.assertEqual([c.args[0][1] for c in self.run_cmd.call_args_list],
                         ["--check-validity", "--check-validity"])

    def test_installed_copy(self):
        self.store.add(self.metal_path)
        app = self.mounted / "Xcode-26.2.app"
        (app / "Contents").mkdir(parents=True)
        (app / "Contents/Info.plist").write_bytes(p.plistlib.dumps({"CFBundleShortVersionString": "26.2"}))
        self.local.append(app)
        p.main(self.pins, [])
        self.assertIn(self.xcode_path, self.store)

    def test_missing_first_launch_stops_before_download(self):
        self.store.add(self.xcode_path)
        def first_launch(cmd, **opts):
            if "-checkFirstLaunchStatus" in cmd:
                return p.subprocess.CompletedProcess(cmd, 1)
            return self.command(cmd, **opts)

        self.run_cmd.side_effect = first_launch
        with self.assertRaisesRegex(p.ProvisionError, "runFirstLaunch"):
            p.main(self.pins, [])
        self.assertFalse(self.downloaded)

    def test_wrong_asset_version_is_rejected(self):
        self.store.add(self.xcode_path)
        self.pins[1] = "17.3.2.0"
        with self.assertRaisesRegex(p.ProvisionError, "did not provide"):
            p.main(self.pins, [])
        self.assertTrue(self.downloaded)
        self.assertNotIn(self.metal_path, self.store)

    def test_wrong_archive_is_rejected(self):
        self.xcode_path = "/nix/store/wrong-Xcode.app"
        with self.assertRaisesRegex(p.ProvisionError, "did not match"):
            p.main(self.pins, ["--xip", __file__])
        self.assertNotIn(self.xcode_path, self.store)

    def test_unpinned_metal_reports_hash(self):
        self.store.add(self.xcode_path)
        self.pins[3] = ""
        with self.assertRaisesRegex(p.ProvisionError, "metalHash.*sha256-example"):
            p.main(self.pins, [])
        self.assertNotIn(self.metal_path, self.store)

    def test_wrong_metal_hash_is_rejected(self):
        self.store.add(self.xcode_path)
        self.metal_path = "/nix/store/wrong-Metal.xctoolchain"
        with self.assertRaisesRegex(p.ProvisionError, "pinned hash"):
            p.main(self.pins, [])
        self.assertNotIn(self.metal_path, self.store)


original_glob = Path.glob
if __name__ == "__main__":
    unittest.main()
