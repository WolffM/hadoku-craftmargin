"""Unit tests for tools/tradewinds_install.py: the release install TradewindsUpdater.exe
and the Linux one-line install share. The network is stood in for: latest_version and
download are replaced, and every zip is built here."""

import io
import os
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import tradewinds_install as install  # noqa: E402

# Stands in for the addon's update_prices.py: notes how it was called.
FAKE_UPDATER = """import sys
from pathlib import Path
Path(__file__).with_name("called").write_text(" ".join(sys.argv[1:]))
"""


def release_zip(version, extra=None, data="zip"):
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        archive.writestr("Tradewinds/Tradewinds.toc", f"## Interface: 16001\n## Version: {version}\n")
        archive.writestr("Tradewinds/Core.lua", "-- core\n")
        archive.writestr("Tradewinds/Data/Prices.lua", f"-- prices from the {data}\n")
        archive.writestr("Tradewinds/Updater/update_prices.py", FAKE_UPDATER)
        for name, text in (extra or {}).items():
            archive.writestr(name, text)
    buffer.seek(0)
    return buffer


class Folder(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)
        self.wow = self.root / "_forever_"
        self.wow.mkdir()
        self.addon = self.wow / "Interface" / "AddOns" / "Tradewinds"

    def tearDown(self):
        self.folder.cleanup()


class CheckZip(Folder):
    def refused(self, name):
        with self.assertRaises(ValueError):
            install.unpack(release_zip("v1.0.0", {name: "x"}), self.wow / "Interface" / "AddOns")
        # Nothing was written, not even beside the AddOns folder.
        self.assertFalse(self.addon.exists())
        self.assertEqual([p.name for p in self.root.rglob("*") if p.is_file()], [])

    def test_a_path_out_of_the_folder(self):
        self.refused("Tradewinds/../../evil.lua")

    def test_another_addon(self):
        self.refused("SomethingElse/SomethingElse.toc")

    def test_an_absolute_path(self):
        self.refused("/etc/evil")

    def test_a_windows_path(self):
        self.refused("Tradewinds\\..\\evil.lua")

    def test_no_toc(self):
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w") as archive:
            archive.writestr("Tradewinds/Core.lua", "")
        with self.assertRaisesRegex(ValueError, "no Tradewinds/Tradewinds.toc"):
            install.unpack(buffer, self.wow / "Interface" / "AddOns")


class Unpack(Folder):
    def test_a_fresh_install_has_the_zips_data(self):
        self.assertTrue(install.unpack(release_zip("v1.0.0"), self.addon.parent))
        self.assertEqual(install.installed_version(self.wow), "v1.0.0")
        self.assertIn("from the zip", (self.addon / "Data" / "Prices.lua").read_text())
        # The staging folder is gone: only the addon is left in AddOns.
        self.assertEqual([p.name for p in self.addon.parent.iterdir()], ["Tradewinds"])

    def test_an_update_keeps_the_updaters_data_and_drops_old_files(self):
        install.unpack(release_zip("v1.0.0", {"Tradewinds/Gone.lua": ""}), self.addon.parent)
        (self.addon / "Data" / "Prices.lua").write_text("-- fresh from the updater\n")
        self.assertFalse(install.unpack(release_zip("v1.1.0"), self.addon.parent))
        self.assertEqual(install.installed_version(self.wow), "v1.1.0")
        self.assertIn("from the updater", (self.addon / "Data" / "Prices.lua").read_text())
        self.assertFalse((self.addon / "Gone.lua").exists())
        self.assertEqual([p.name for p in self.addon.parent.iterdir()], ["Tradewinds"])

    def test_a_failed_swap_puts_the_old_addon_back(self):
        install.unpack(release_zip("v1.0.0"), self.addon.parent)
        (self.addon / "Data" / "Prices.lua").write_text("-- fresh from the updater\n")
        real_rename = Path.rename

        def rename(path, target):
            if path.name == "Tradewinds" and Path(target) == self.addon:
                raise PermissionError("in use")
            return real_rename(path, target)

        with mock.patch.object(Path, "rename", rename), self.assertRaises(PermissionError):
            install.unpack(release_zip("v1.1.0"), self.addon.parent)
        self.assertEqual(install.installed_version(self.wow), "v1.0.0")
        self.assertIn("from the updater", (self.addon / "Data" / "Prices.lua").read_text())
        self.assertEqual([p.name for p in self.addon.parent.iterdir()], ["Tradewinds"])


class EnsureAddon(Folder):
    def test_nothing_installed_gets_the_newest_release(self):
        with mock.patch.object(install, "latest_version", return_value="v2.0.0"), \
                mock.patch.object(install, "download", return_value=release_zip("v2.0.0").getvalue()) as fetched:
            self.assertEqual(install.ensure_addon(self.wow), ("installed", None, "v2.0.0", True))
        fetched.assert_called_once_with(f"{install.LATEST}/Tradewinds.zip")

    def test_an_older_release_is_updated(self):
        install.unpack(release_zip("v1.0.0"), self.addon.parent)
        with mock.patch.object(install, "latest_version", return_value="v2.0.0"), \
                mock.patch.object(install, "download", return_value=release_zip("v2.0.0").getvalue()):
            self.assertEqual(install.ensure_addon(self.wow), ("updated", "v1.0.0", "v2.0.0", False))

    def test_the_newest_release_is_left(self):
        install.unpack(release_zip("v2.0.0"), self.addon.parent)
        with mock.patch.object(install, "latest_version", return_value="v2.0.0"), \
                mock.patch.object(install, "download") as fetched:
            self.assertEqual(install.ensure_addon(self.wow), ("current", "v2.0.0", "v2.0.0", False))
        fetched.assert_not_called()

    def test_a_copy_from_the_source_is_left_without_asking(self):
        install.unpack(release_zip("@project-version@"), self.addon.parent)
        with mock.patch.object(install, "latest_version") as asked:
            self.assertEqual(install.ensure_addon(self.wow)[0], "source")
        asked.assert_not_called()

    def test_a_given_zip_is_installed_over_anything(self):
        install.unpack(release_zip("@project-version@"), self.addon.parent)
        zip_path = self.root / "Tradewinds.zip"
        zip_path.write_bytes(release_zip("v3.0.0").getvalue())
        with mock.patch.object(install, "latest_version") as asked:
            self.assertEqual(install.ensure_addon(self.wow, str(zip_path))[:3], ("updated", "@project-version@", "v3.0.0"))
        asked.assert_not_called()


class LinuxCandidates(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)

    def tearDown(self):
        self.folder.cleanup()

    def forever(self, prefix, program_files="Program Files (x86)"):
        path = self.root / prefix / "drive_c" / program_files / "World of Warcraft" / "_forever_"
        path.mkdir(parents=True)
        return path

    def test_the_layouts(self):
        home, mnt = self.root / "home", self.root / "mnt"
        expected = [
            self.forever("home/.wine"),
            self.forever("home/Games/battlenet"),                                  # Lutris
            self.forever("home/.local/share/Steam/steamapps/compatdata/123/pfx"),  # Proton
            self.forever("home/.local/share/bottles/bottles/WoW", "Program Files"),
            self.forever("mnt/games/Battlenet/compatdata/0/pfx"),                  # a library of its own
        ]
        expected[1].with_name("_retail_").mkdir()  # beside it, never taken for it
        found = install.linux_candidates([home, mnt, mnt / "games"])
        self.assertEqual(sorted(found), sorted(expected))
        self.assertEqual(len(found), len(set(found)))

    def test_none(self):
        (self.root / "home" / "Games").mkdir(parents=True)
        self.assertEqual(install.linux_candidates([self.root / "home"]), [])


class Units(unittest.TestCase):
    def test_paths_with_spaces_and_systemd_specials(self):
        service, timer = install.units("/usr/bin/python3", "/g/Program Files (x86)/Updater/update_prices.py",
                                       "/g/100% $HOME/_forever_")
        self.assertIn('ExecStart="/usr/bin/python3" -B "/g/Program Files (x86)/Updater/update_prices.py" '
                      '--wow-dir "/g/100%% $$HOME/_forever_" --if-playing', service)
        self.assertIn("OnCalendar=*:00/2", timer)


class LinuxMain(Folder):
    """main() as the one-line install runs it, with systemctl stood in for."""

    def setUp(self):
        super().setUp()
        self.config = self.root / "config"
        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        self.calls = self.root / "systemctl-calls"
        systemctl = bin_dir / "systemctl"
        systemctl.write_text(f'#!/bin/sh\necho "$*" >> "{self.calls}"\n')
        systemctl.chmod(0o755)
        self.zip = self.root / "Tradewinds.zip"
        self.zip.write_bytes(release_zip("v1.0.0").getvalue())
        # Its own config and cache, and no network: a release downloaded here would run its
        # real updater, which fetches every house of the region into the cache.
        self.env = mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": str(self.config),
                                                "XDG_CACHE_HOME": str(self.root / "cache"),
                                                "PATH": f"{bin_dir}{os.pathsep}{os.environ['PATH']}"})
        self.env.start()
        self.offline = mock.patch.object(install, "download", side_effect=AssertionError("no network in tests"))
        self.offline.start()

    def tearDown(self):
        self.offline.stop()
        self.env.stop()
        super().tearDown()

    def main(self, *argv):
        with mock.patch("sys.stdout", io.StringIO()) as out, mock.patch("sys.stderr", io.StringIO()) as err:
            code = install.main(list(argv))
        return code, out.getvalue() + err.getvalue()

    def test_install_and_fetch_once(self):
        code, said = self.main("--wow-dir", str(self.wow), "--zip", str(self.zip))
        self.assertEqual(code, 0, said)
        self.assertIn("Installed Tradewinds v1.0.0", said)
        # The zip's prices are the release day's, so the first fetch is forced.
        self.assertEqual((self.addon / "Updater" / "called").read_text(), f"--wow-dir {self.wow} --force")
        self.assertEqual((self.config / "tradewinds" / "wow_dir").read_text().strip(), str(self.wow))
        self.assertIn("run this same line again", said)
        # Nothing runs on its own: no timer, systemd not even asked.
        self.assertFalse((self.config / "systemd").exists())
        self.assertFalse(self.calls.exists())

        # Run again: the saved folder is used, the updater's Data is kept, and it fetches again.
        (self.addon / "Data" / "Prices.lua").write_text("-- fresh\n")
        (self.addon / "Updater" / "called").unlink()
        self.zip.write_bytes(release_zip("v1.1.0").getvalue())
        code, said = self.main("--zip", str(self.zip))
        self.assertEqual(code, 0, said)
        self.assertIn("Updated Tradewinds from v1.0.0 to v1.1.0", said)
        self.assertEqual((self.addon / "Data" / "Prices.lua").read_text(), "-- fresh\n")
        self.assertEqual((self.addon / "Updater" / "called").read_text(), f"--wow-dir {self.wow}")
        self.assertFalse(self.calls.exists())

    def test_auto_fetches_while_the_game_runs_until_removed(self):
        code, said = self.main("--wow-dir", str(self.wow), "--zip", str(self.zip), "--auto")
        self.assertEqual(code, 0, said)
        service = (self.config / "systemd" / "user" / install.SERVICE).read_text()
        self.assertIn(f'"{self.addon / "Updater" / "update_prices.py"}" --wow-dir "{self.wow}" --if-playing', service)
        self.assertEqual(self.calls.read_text().splitlines(),
                         ["--user show-environment", "--user daemon-reload",
                          f"--user enable --now {install.TIMER}", f"--user restart {install.TIMER}"])
        self.assertIn("While WoW: Forever runs", said)

        # Run again without --auto, as to update: the timer stays, its units written anew.
        (self.config / "systemd" / "user" / install.SERVICE).write_text("an older service\n")
        code, said = self.main("--zip", str(self.zip))
        self.assertEqual(code, 0, said)
        self.assertIn("--if-playing", (self.config / "systemd" / "user" / install.SERVICE).read_text())

        code, said = self.main("--remove")
        self.assertEqual(code, 0, said)
        self.assertFalse((self.config / "systemd" / "user" / install.TIMER).exists())
        self.assertIn(f"--user disable --now {install.TIMER}", self.calls.read_text())
        self.assertTrue(self.addon.is_dir())

    def test_no_game_found_says_how_to_name_it(self):
        with mock.patch.object(install, "linux_candidates", return_value=[]):
            code, said = self.main()
        self.assertEqual(code, 2)
        self.assertIn("--wow-dir", said)

    def test_two_games_found_lists_them(self):
        two = [self.root / "a" / "_forever_", self.root / "b" / "_forever_"]
        with mock.patch.object(install, "linux_candidates", return_value=two):
            code, said = self.main()
        self.assertEqual(code, 2)
        self.assertIn(str(two[1]), said)

    def test_runs_as_a_pipe_into_python(self):
        # How the README runs it: the file on stdin, arguments after "-".
        script = (ROOT / "tools" / "tradewinds_install.py").read_bytes()
        done = subprocess.run([sys.executable, "-", "--wow-dir", str(self.wow), "--zip", str(self.zip)],
                              input=script, capture_output=True, env=os.environ)
        self.assertEqual(done.returncode, 0, done.stderr.decode())
        self.assertIn(b"Installed Tradewinds v1.0.0", done.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=1)
