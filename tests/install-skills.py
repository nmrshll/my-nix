"""Regression tests for the development-shell skill installer."""

import importlib.util
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "modules" / "install-skills.py"
spec = importlib.util.spec_from_file_location("installer", SCRIPT)
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class SkillUpdateTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.source = root / "source"
        self.source.mkdir()
        (self.source / "SKILL.md").write_text("one")
        (self.source / "refs").mkdir()
        (self.source / "refs/example").write_text("original")
        self.dest = root / "skills/demo"
        self.dest.parent.mkdir()
        self.record = root / "state/demo"

    def sync(self, duplicate=False, legacy=None):
        installer.main(self.dest.parent, self.record.parent, {"demo": str(self.source)},
                       legacy or {}, {str(self.source)} if duplicate else set())

    def test_refresh_and_noop(self):
        self.sync()
        (self.source / "SKILL.md").write_text("two")
        (self.source / "refs/example").unlink()
        (self.source / "new").write_text("new")
        self.sync()
        self.assertEqual(installer.fingerprint(self.dest), installer.fingerprint(self.source))
        inode = self.dest.stat().st_ino
        self.sync()
        self.assertEqual(inode, self.dest.stat().st_ino)

    def test_local_changes_hold_entire_skill(self):
        self.sync()
        baseline = self.record.read_text()
        (self.source / "SKILL.md").write_text("two")
        for change in (
            lambda p: p.write_text("edit"),
            lambda p: p.unlink(),
            lambda p: p.chmod(0o755),
            lambda p: (p.parent / "extra").write_text("mine"),
            lambda p: (p.parent / "empty").mkdir(),
        ):
            with self.subTest(change=change):
                change(self.dest / "refs/example")
                local = installer.fingerprint(self.dest)
                self.sync()
                self.assertEqual(installer.fingerprint(self.dest), local)
                self.assertEqual(self.record.read_text(), baseline)
                shutil.rmtree(self.dest / "refs")
                shutil.copytree(self.source / "refs", self.dest / "refs")
        self.sync()
        self.assertEqual((self.dest / "SKILL.md").read_text(), "two")

    def test_adopt_matching_copy_only(self):
        shutil.copytree(self.source, self.dest)
        (self.dest / "SKILL.md").write_text("unknown")
        self.sync()
        self.assertFalse(self.record.exists())
        self.assertEqual((self.dest / "SKILL.md").read_text(), "unknown")
        (self.dest / "SKILL.md").write_text("one")
        self.sync()
        self.assertEqual(self.record.read_text(), installer.fingerprint(self.source))

    def test_known_previous_version(self):
        shutil.copytree(self.source, self.dest)
        old = installer.fingerprint(self.source)
        (self.source / "SKILL.md").write_text("two")
        self.sync(legacy={"demo": old})
        self.assertEqual((self.dest / "SKILL.md").read_text(), "two")

    def test_global_duplicate_and_symlinks(self):
        self.sync(duplicate=True)
        self.assertFalse(self.dest.exists())
        self.dest.symlink_to(self.source)
        self.sync()
        self.assertTrue(self.dest.is_symlink())
        self.dest.unlink()
        self.sync()
        ref = self.dest / "refs/example"
        ref.unlink()
        ref.symlink_to(self.source / "refs/example")
        (self.source / "SKILL.md").write_text("two")
        self.sync()
        self.assertTrue(ref.is_symlink())
        self.assertEqual((self.dest / "SKILL.md").read_text(), "one")

    def test_failed_swap_restores_original(self):
        self.sync()
        (self.source / "SKILL.md").write_text("two")
        rename = Path.rename

        def fail_swap(path, target):
            if path.name == "new":
                raise OSError("failed swap")
            return rename(path, target)

        with patch.object(Path, "rename", fail_swap):
            self.sync()
        self.assertEqual((self.dest / "SKILL.md").read_text(), "one")
        self.assertEqual(self.record.read_text(), installer.fingerprint(self.dest))
        self.sync()
        self.assertEqual((self.dest / "SKILL.md").read_text(), "two")

    def test_edit_during_staging(self):
        self.sync()
        (self.source / "SKILL.md").write_text("two")
        copy = shutil.copytree

        def edit(*args, **kwargs):
            (self.dest / "SKILL.md").write_text("during sync")
            return copy(*args, **kwargs)

        with patch.object(shutil, "copytree", edit):
            self.sync()
        self.assertEqual((self.dest / "SKILL.md").read_text(), "during sync")
        self.assertEqual(list(self.dest.parent.iterdir()), [self.dest])


if __name__ == "__main__":
    unittest.main()
