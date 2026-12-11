"""TradewindsUpdater.exe: the Tradewinds addon and fresh prices for it on Windows,
without Python.

Double-clicked, it finds the game's _forever_ folder, installs the addon's newest
release there (or updates it), copies itself to %LOCALAPPDATA%\\Tradewinds and
registers a Task Scheduler task that runs that copy with --run every five minutes.
Double-clicked again, it offers a newer release if there is one, else to remove the
task. The install itself is tools/tradewinds_install.py, shared with Linux.
--run runs the update_prices.py the installed addon carries in its Updater folder,
so the updater always matches the addon's version; the copy frozen into the exe is
used only when the addon has none.

  TradewindsUpdater.exe                                  set up, or offer to remove
  TradewindsUpdater.exe --run                            fetch prices once: what the task runs
  TradewindsUpdater.exe --setup --wow-dir DIR --quiet    set up without dialogs
  TradewindsUpdater.exe --setup --zip FILE ...           install that zip, not the newest release
  TradewindsUpdater.exe --remove                         remove the task and the folder

Built and tried on Windows by .github/workflows/release.yml. A windowed exe has no
console, so everything it says goes to updater.log in that folder too.
"""

import argparse
import contextlib
import io
import os
import runpy
import shutil
import string
import subprocess
import sys
import time
import traceback
import zipfile
from pathlib import Path
from xml.sax.saxutils import escape

import tradewinds_install as install

TASK = "Tradewinds prices"
ADDON = install.ADDON
HOME = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "Tradewinds"
EXE = HOME / "TradewindsUpdater.exe"
LOG = HOME / "updater.log"
# The same file update_prices.py reads the game's folder from on Windows.
WOW_DIR_FILE = HOME / "wow_dir"
LOG_MAX = 1_000_000


def candidates(saved, install_path, drives):
    """Folders that may be the game's _forever_, the likeliest first: the one chosen
    before, the sibling of the folder Blizzard's registry key names (it names a flavour's
    folder such as _retail_, or the game's own), then the usual places on each drive."""
    found = [Path(saved)] if saved else []
    if install_path:
        found += [Path(install_path).parent / "_forever_", Path(install_path) / "_forever_"]
    for drive in drives:
        for base in ("Program Files (x86)", "Program Files", "", "Games"):
            found.append(Path(drive, base, "World of Warcraft", "_forever_"))
    return found


def find_wow_dir(paths):
    return next((path for path in paths if path.is_dir()), None)


def task_xml(exe):
    """The task: the exe with --run every five minutes from now on, as the user who set
    it up, on battery too, and never two at once."""
    return f"""<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>Tradewinds: fetch WoW: Forever auction prices from Umbral Market</Description></RegistrationInfo>
  <Triggers>
    <TimeTrigger>
      <StartBoundary>2026-01-01T00:00:00</StartBoundary>
      <Repetition><Interval>PT5M</Interval></Repetition>
    </TimeTrigger>
  </Triggers>
  <Principals><Principal id="Author"><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <ExecutionTimeLimit>PT10M</ExecutionTimeLimit>
  </Settings>
  <Actions Context="Author"><Exec><Command>{escape(str(exe))}</Command><Arguments>--run</Arguments></Exec></Actions>
</Task>
"""


def log(text):
    HOME.mkdir(parents=True, exist_ok=True)
    if LOG.exists() and LOG.stat().st_size > LOG_MAX:
        LOG.write_text(LOG.read_text(encoding="utf-8", errors="replace")[-LOG_MAX // 2:], encoding="utf-8")
    with LOG.open("a", encoding="utf-8") as file:
        file.write(f"== {time.strftime('%Y-%m-%d %H:%M:%S')}\n{text.rstrip()}\n")


def run(wow_dir, force=False):
    """Runs the addon's updater once and logs what it said: (exit code, what it said)."""
    script = wow_dir / ADDON / "Updater" / "update_prices.py"
    said, argv = io.StringIO(), sys.argv
    sys.argv = [str(script), "--wow-dir", str(wow_dir)] + (["--force"] if force else [])
    with contextlib.redirect_stdout(said), contextlib.redirect_stderr(said):
        try:
            if script.is_file():
                runpy.run_path(str(script), run_name="__main__")
                code = 0
            else:
                print(f"{script} is missing: using the updater in this exe, which may not match the addon")
                import update_prices
                code = update_prices.main()
        except SystemExit as stop:
            code = stop.code or 0
        except Exception:
            traceback.print_exc()
            code = 1
        finally:
            sys.argv = argv
    log(said.getvalue())
    return code, said.getvalue().strip()


def schtasks(*args):
    return subprocess.run(["schtasks", *args], capture_output=True, text=True, errors="replace",
                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))


def task_exists():
    return schtasks("/Query", "/TN", TASK).returncode == 0


def setup(wow_dir, zip_file=None):
    """Installs or updates the addon, copies the exe home, registers the task and fetches
    prices once: (exit code, message)."""
    try:
        happened, before, now, zip_data = install.ensure_addon(wow_dir, zip_file)
        news = install.news(happened, before, now)
    except (OSError, ValueError, KeyError, zipfile.BadZipFile) as error:
        if install.installed_version(wow_dir) is None:
            return 1, f"Could not install the Tradewinds addon in {wow_dir / ADDON}:\n{error}"
        zip_data, news = False, f"Could not check for a newer Tradewinds: {error}"
    log(news)
    HOME.mkdir(parents=True, exist_ok=True)
    WOW_DIR_FILE.write_text(str(wow_dir), encoding="utf-8")
    if Path(sys.executable).resolve() != EXE.resolve():
        shutil.copy2(sys.executable, EXE)
    xml = HOME / "task.xml"
    xml.write_text(task_xml(EXE), encoding="utf-16")
    made = schtasks("/Create", "/TN", TASK, "/XML", str(xml), "/F")
    xml.unlink()
    if made.returncode:
        return 1, f"Could not create the scheduled task:\n{made.stdout}{made.stderr}"
    # Prices the zip carried are the release day's; the updater would call them current
    # when its cache is, so it is told to write them again.
    code, said = run(wow_dir, force=zip_data)
    last = said.splitlines()[-1] if said else ""
    first = "Prices fetched." if code == 0 else f"The first fetch failed (see {LOG}):"
    return code, (f"{news}\n\nTradewinds will fetch prices every 5 minutes for {wow_dir}.\n\n{first}\n{last}\n\n"
                  "Type /reload in game to load them.")


def newer_release(wow_dir):
    """(installed, newest) when a newer release than the installed one is out, else None."""
    have = install.installed_version(wow_dir)
    if not have or not install.RELEASED.match(have):
        return None
    try:
        latest = install.latest_version()
    except (OSError, ValueError, KeyError) as error:
        log(f"Could not check for a newer Tradewinds: {error}")
        return None
    return (have, latest) if latest != have else None


def remove():
    """Removes the task and the folder: what could not be removed."""
    problems = []
    if task_exists():
        gone = schtasks("/Delete", "/TN", TASK, "/F")
        if gone.returncode:
            problems.append(gone.stdout + gone.stderr)
    if HOME.exists():
        shutil.rmtree(HOME, onexc=lambda _function, path, error: problems.append(f"{path}: {error}"))
    return problems


def dialog(kind, message):
    """A message box (showinfo, showerror, askyesno) or, for "pick", a folder picker."""
    from tkinter import Tk, filedialog, messagebox
    root = Tk()
    root.withdraw()
    try:
        if kind == "pick":
            return filedialog.askdirectory(title=message, mustexist=True)
        return getattr(messagebox, kind)("Tradewinds", message)
    finally:
        root.destroy()


def drives():
    return [f"{letter}:\\" for letter in string.ascii_uppercase if os.path.isdir(f"{letter}:\\")]


def registry_install_path():
    import winreg
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE,
                            r"SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft") as key:
            return winreg.QueryValueEx(key, "InstallPath")[0]
    except FileNotFoundError:
        return None


def saved_wow_dir():
    return WOW_DIR_FILE.read_text(encoding="utf-8").strip() if WOW_DIR_FILE.exists() else None


def main():
    parser = argparse.ArgumentParser(description="Fresh prices for the Tradewinds addon.")
    parser.add_argument("--run", action="store_true", help="fetch prices once")
    parser.add_argument("--setup", action="store_true", help="set up without asking to remove first")
    parser.add_argument("--remove", action="store_true", help="remove the task and the folder")
    parser.add_argument("--wow-dir", help="the game's _forever_ folder")
    parser.add_argument("--zip", help="install this release zip, not the newest release")
    parser.add_argument("--quiet", action="store_true", help="no dialogs; see updater.log")
    args = parser.parse_args()

    def say(message, kind="showinfo"):
        log(message)
        return None if args.quiet else dialog(kind, message)

    if args.run:
        wow_dir = args.wow_dir or saved_wow_dir()
        if not wow_dir:
            log("No game folder saved: run TradewindsUpdater.exe once by double-clicking it.")
            return 2
        return run(Path(wow_dir))[0]

    if not args.remove and not args.setup and task_exists():
        saved = args.wow_dir or saved_wow_dir()
        newer = newer_release(Path(saved)) if saved else None
        if newer:
            if not say(f"Tradewinds {newer[1]} is out; you have {newer[0]}.\n\nInstall it?", "askyesno"):
                return 0
            args.wow_dir = saved
        else:
            args.remove = say("Tradewinds is up to date and fetches prices on this PC.\n\n"
                              "Stop fetching prices and remove the task?", "askyesno")
            if not args.remove:
                return 0
    if args.remove:
        problems = remove()
        if problems:
            say("Could not remove everything:\n" + "\n".join(problems), "showerror")
            return 1
        # Not logged: the log would make the folder just removed again.
        if not args.quiet:
            dialog("showinfo", "Tradewinds no longer fetches prices.")
        return 0

    if not getattr(sys, "frozen", False):
        sys.exit("Setting up needs the built TradewindsUpdater.exe, not this script.")
    wow_dir = Path(args.wow_dir) if args.wow_dir else find_wow_dir(
        candidates(saved_wow_dir(), registry_install_path(), drives()))
    if wow_dir is None and not args.quiet:
        picked = dialog("pick", "Where is World of Warcraft's _forever_ folder?")
        wow_dir = Path(picked) if picked else None
        if wow_dir and (wow_dir / "_forever_").is_dir():
            wow_dir = wow_dir / "_forever_"
    if wow_dir is None:
        say("No _forever_ folder found or chosen.", "showerror")
        return 1
    code, message = setup(wow_dir, args.zip)
    say(message, "showerror" if code else "showinfo")
    return code


if __name__ == "__main__":
    sys.exit(main())
