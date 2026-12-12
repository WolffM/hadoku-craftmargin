"""Unit tests for tools/windows_updater.py, the parts that need no Windows: where it
looks for the game, the task it registers, how it tells the game from other programs,
the watcher's loop, and how it runs the addon's updater. The rest (the task itself,
the process list, the window) is tried on a Windows runner by release.yml."""

import importlib.util
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))  # windows_updater imports tradewinds_install from beside itself
spec = importlib.util.spec_from_file_location("windows_updater", ROOT / "tools" / "windows_updater.py")
windows_updater = importlib.util.module_from_spec(spec)
spec.loader.exec_module(windows_updater)

NS = {"t": "http://schemas.microsoft.com/windows/2004/02/mit/task"}


class FindWowDir(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)

    def tearDown(self):
        self.folder.cleanup()

    def make(self, *parts):
        path = self.root.joinpath(*parts)
        path.mkdir(parents=True)
        return path

    def find(self, saved=None, install_path=None, drives=()):
        return windows_updater.find_wow_dir(windows_updater.candidates(saved, install_path, drives))

    def test_registry_names_a_flavour_folder_and_forever_is_beside_it(self):
        retail = self.make("C", "Games", "World of Warcraft", "_retail_")
        forever = self.make("C", "Games", "World of Warcraft", "_forever_")
        self.assertEqual(self.find(install_path=str(retail) + "/"), forever)

    def test_registry_names_the_game_folder(self):
        forever = self.make("C", "WoW", "_forever_")
        self.assertEqual(self.find(install_path=str(forever.parent)), forever)

    def test_usual_places_on_every_drive(self):
        self.make("C", "Program Files (x86)", "World of Warcraft", "_retail_")
        forever = self.make("D", "Games", "World of Warcraft", "_forever_")
        drives = [str(self.root / "C"), str(self.root / "D")]
        self.assertEqual(self.find(install_path=str(self.root / "nowhere" / "_retail_"), drives=drives), forever)

    def test_the_saved_choice_comes_first_while_it_exists(self):
        chosen = self.make("E", "elsewhere", "_forever_")
        usual = self.make("C", "World of Warcraft", "_forever_")
        drives = [str(self.root / "C")]
        self.assertEqual(self.find(saved=str(chosen), drives=drives), chosen)
        chosen.rmdir()
        self.assertEqual(self.find(saved=str(chosen), drives=drives), usual)

    def test_nothing_found(self):
        self.make("C", "World of Warcraft", "_retail_")
        self.assertIsNone(self.find(drives=[str(self.root / "C")]))


class TaskXml(unittest.TestCase):
    def test_the_task_as_schtasks_reads_it(self):
        exe = r"C:\Users\A & B\AppData\Local\Tradewinds\TradewindsUpdater.exe"
        # Written as UTF-16, as schtasks /XML wants it.
        task = ET.fromstring(windows_updater.task_xml(exe, "PC\\A & B").encode("utf-16"))

        def text(path):
            return task.find(path, NS).text

        self.assertEqual(text("t:Actions/t:Exec/t:Command"), exe)
        self.assertEqual(text("t:Actions/t:Exec/t:Arguments"), "--watch")
        # Started at this user's logon, once: no repetition that would unpack the exe again.
        self.assertEqual(text("t:Triggers/t:LogonTrigger/t:UserId"), "PC\\A & B")
        self.assertIsNone(task.find("t:Triggers/t:TimeTrigger", NS))
        self.assertIsNone(task.find(".//t:Repetition", NS))
        self.assertEqual(text("t:Settings/t:MultipleInstancesPolicy"), "IgnoreNew")
        self.assertEqual(text("t:Settings/t:DisallowStartIfOnBatteries"), "false")
        self.assertEqual(text("t:Settings/t:StopIfGoingOnBatteries"), "false")
        # The watcher runs until logoff: no time limit.
        self.assertEqual(text("t:Settings/t:ExecutionTimeLimit"), "PT0S")
        # Run as the user who set it up, with no rights beyond theirs.
        self.assertEqual(text("t:Principals/t:Principal/t:UserId"), "PC\\A & B")
        self.assertEqual(text("t:Principals/t:Principal/t:LogonType"), "InteractiveToken")
        self.assertEqual(text("t:Principals/t:Principal/t:RunLevel"), "LeastPrivilege")


class IsGame(unittest.TestCase):
    WOW = r"C:\Program Files (x86)\World of Warcraft\_forever_"

    def test_the_games_exe_in_its_folder(self):
        self.assertTrue(windows_updater.is_game(self.WOW + r"\Wow.exe", self.WOW))
        self.assertTrue(windows_updater.is_game(self.WOW.lower() + r"\WOW.EXE", self.WOW + "\\"))

    def test_another_flavour_or_program_is_not(self):
        self.assertFalse(windows_updater.is_game(r"C:\Program Files (x86)\World of Warcraft\_retail_\Wow.exe",
                                                 self.WOW))
        self.assertFalse(windows_updater.is_game(r"C:\Program Files (x86)\Battle.net\Battle.net.exe", self.WOW))
        self.assertFalse(windows_updater.is_game(self.WOW + r"\Utils\Wow.exe", self.WOW))


class Watch(unittest.TestCase):
    def test_fetches_only_while_the_game_runs(self):
        playing = iter([False, True, True, False])
        fetched, slept = [], []
        saved = windows_updater.run, windows_updater.log
        windows_updater.run = lambda wow_dir: fetched.append(len(slept))
        windows_updater.log = lambda text: None
        try:
            windows_updater.watch(Path("_forever_"), lambda wow_dir: next(playing), sleep=slept.append,
                                  going=lambda: len(slept) < 4)
        finally:
            windows_updater.run, windows_updater.log = saved
        # Looked four times, fetched on the second and third, slept the interval each time.
        self.assertEqual(fetched, [1, 2])
        self.assertEqual(slept, [windows_updater.WATCH_INTERVAL] * 4)


class Summary(unittest.TestCase):
    def test_what_a_fetch_says(self):
        self.assertIn("New prices fetched", windows_updater.summary(
            0, "your characters' houses: 2 tracked, 2 refreshed (us-pve-alliance, us-pve-neutral); 9 recipes -> D"))
        self.assertIn("next scan is due around 17:28", windows_updater.summary(
            0, "prices are current; the next scan is due around 17:28"))
        said = windows_updater.summary(1, "Traceback...\nURLError: no network")
        self.assertIn("Could not fetch prices", said)
        self.assertIn("URLError: no network", said)


class Run(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)
        self.saved = windows_updater.HOME, windows_updater.LOG
        windows_updater.HOME = self.root / "home"
        windows_updater.LOG = windows_updater.HOME / "updater.log"

    def tearDown(self):
        windows_updater.HOME, windows_updater.LOG = self.saved
        self.folder.cleanup()

    def test_runs_the_addons_updater_and_logs_what_it_said(self):
        updater = self.root / "_forever_" / windows_updater.ADDON / "Updater"
        updater.mkdir(parents=True)
        # Like update_prices.py: it reads files beside itself and ends in sys.exit.
        (updater / "note.txt").write_text("beside")
        (updater / "update_prices.py").write_text(
            "import sys\nfrom pathlib import Path\n"
            "print(Path(__file__).with_name('note.txt').read_text(), sys.argv[1:])\n"
            "print('oops', file=sys.stderr)\nsys.exit(3)\n")
        code, said = windows_updater.run(self.root / "_forever_")
        self.assertEqual(code, 3)
        self.assertEqual(said, f"beside ['--wow-dir', '{self.root / '_forever_'}']\noops")
        self.assertIn(said, windows_updater.LOG.read_text())

    def test_a_crash_is_logged_not_raised(self):
        updater = self.root / "_forever_" / windows_updater.ADDON / "Updater"
        updater.mkdir(parents=True)
        (updater / "update_prices.py").write_text("raise ValueError('bad answer')\n")
        code, said = windows_updater.run(self.root / "_forever_")
        self.assertEqual(code, 1)
        self.assertIn("ValueError: bad answer", said)

    def test_the_log_is_cut_when_large(self):
        windows_updater.HOME.mkdir()
        windows_updater.LOG.write_text("x" * (windows_updater.LOG_MAX + 10))
        windows_updater.log("newest")
        text = windows_updater.LOG.read_text()
        self.assertLess(len(text), windows_updater.LOG_MAX // 2 + 100)
        self.assertTrue(text.rstrip().endswith("newest"))


if __name__ == "__main__":
    unittest.main()
