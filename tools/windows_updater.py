"""TradewindsUpdater.exe: the Tradewinds addon and its prices on Windows, without Python.

Opened, it fetches prices once and says what it fetched, in a small window. The first
time, it finds the game's _forever_ folder, installs the addon's newest release there
(or updates it), copies itself to %LOCALAPPDATA%\\Tradewinds and adds a Start menu
entry, Tradewinds prices, that opens that copy. Opened from a download again, it does
the same, which updates the addon and itself. The install itself is
tools/tradewinds_install.py, shared with Linux.

Nothing runs between unless the window's box "Fetch prices on its own while WoW:
Forever runs" is ticked: that adds a Task Scheduler task starting the copy with --watch
at logon, one process that checks every two minutes whether the game runs and fetches
only while it does. A task every few minutes would unpack this whole exe each time.

--run runs the update_prices.py the installed addon carries in its Updater folder, so
the updater always matches the addon's version; the copy frozen into the exe is used
only when the addon has none.

  TradewindsUpdater.exe                                  set up if need be, fetch, show the window
  TradewindsUpdater.exe --run                            fetch prices once, no window
  TradewindsUpdater.exe --watch                          what the task runs
  TradewindsUpdater.exe --setup --wow-dir DIR --quiet    set up and fetch, without the window
  TradewindsUpdater.exe --setup --zip FILE ...           install that zip, not the newest release
  TradewindsUpdater.exe --auto on|off                    fetch on its own while the game runs, or not
  TradewindsUpdater.exe --remove                         remove the task, the Start menu entry and the folder
  TradewindsUpdater.exe --is-playing                     exit 0 while the game runs, else 1

Built and tried on Windows by .github/workflows/release.yml. A windowed exe has no
console, so everything it says goes to updater.log in that folder too.
"""

import argparse
import contextlib
import io
import os
import re
import runpy
import shutil
import string
import subprocess
import sys
import time
import traceback
import zipfile
from pathlib import Path, PureWindowsPath
from xml.sax.saxutils import escape

import tradewinds_install as install

TASK = "Tradewinds prices"
ADDON = install.ADDON
HOME = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "Tradewinds"
EXE = HOME / "TradewindsUpdater.exe"
LOG = HOME / "updater.log"
# The same file update_prices.py reads the game's folder from on Windows.
WOW_DIR_FILE = HOME / "wow_dir"
SHORTCUT = (Path(os.environ.get("APPDATA", Path.home())) / "Microsoft" / "Windows" / "Start Menu" / "Programs"
            / "Tradewinds prices.lnk")
LOG_MAX = 1_000_000
# How often the watcher looks for the game, and fetches while it runs. update_prices.py
# asks Umbral Market nothing until a new scan is due, so most of these cost no request.
WATCH_INTERVAL = 120
NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0)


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


def task_xml(exe, user):
    """The task: the exe with --watch at the user's logon, as that user, with no rights
    beyond theirs, on battery too, for as long as it runs, and never two at once."""
    return f"""<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>Tradewinds: fetch WoW: Forever auction prices from Umbral Market while the game runs</Description></RegistrationInfo>
  <Triggers>
    <LogonTrigger><UserId>{escape(user)}</UserId></LogonTrigger>
  </Triggers>
  <Principals><Principal id="Author"><UserId>{escape(user)}</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author"><Exec><Command>{escape(str(exe))}</Command><Arguments>--watch</Arguments></Exec></Actions>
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


def summary(code, said):
    """What a fetch did, said to a player."""
    if code:
        last = said.splitlines()[-1] if said else ""
        return f"Could not fetch prices (more in {LOG}):\n{last}"
    current = re.search(r"prices are current; the next scan is due around (\d+:\d+)", said)
    if current:
        return (f"You have the newest prices; the next scan is due around {current.group(1)}.\n"
                "Type /reload in game if you have not since the last fetch.")
    return "New prices fetched. Type /reload in game to load them."


def is_game(path, wow_dir):
    """Whether a running program's path is the game's Wow.exe in this _forever_ folder."""
    path = PureWindowsPath(path)
    return path.name.lower() == "wow.exe" and str(path.parent).lower() == str(PureWindowsPath(wow_dir)).lower()


def running_processes():
    """(process id, program path) of every process this user may ask about."""
    import ctypes
    from ctypes import wintypes
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    kernel32.QueryFullProcessImageNameW.argtypes = (wintypes.HANDLE, wintypes.DWORD, wintypes.LPWSTR,
                                                    ctypes.POINTER(wintypes.DWORD))
    kernel32.CloseHandle.argtypes = (wintypes.HANDLE,)
    pids = (wintypes.DWORD * 8192)()
    needed = wintypes.DWORD()
    if not kernel32.K32EnumProcesses(pids, ctypes.sizeof(pids), ctypes.byref(needed)):
        return []
    found = []
    buffer = ctypes.create_unicode_buffer(32768)
    for pid in pids[:needed.value // ctypes.sizeof(wintypes.DWORD)]:
        handle = kernel32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not handle:
            continue
        try:
            size = wintypes.DWORD(len(buffer))
            if kernel32.QueryFullProcessImageNameW(handle, 0, buffer, ctypes.byref(size)):
                found.append((pid, buffer.value))
        finally:
            kernel32.CloseHandle(handle)
    return found


def game_running(wow_dir):
    return any(is_game(path, wow_dir) for _pid, path in running_processes())


def stop_other_copies():
    """Ends every other process of the copy in HOME (the watcher, a window opened from the
    Start menu), so the copy can be replaced or removed. A one-file exe runs as two
    processes, a parent and this, so the parent is spared too."""
    import ctypes
    from ctypes import wintypes
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    kernel32.TerminateProcess.argtypes = (wintypes.HANDLE, wintypes.UINT)
    kernel32.CloseHandle.argtypes = (wintypes.HANDLE,)
    ours = {os.getpid(), os.getppid()}
    home = str(EXE).lower()
    for pid, path in running_processes():
        if path.lower() == home and pid not in ours:
            handle = kernel32.OpenProcess(0x0001, False, pid)  # PROCESS_TERMINATE
            if handle:
                kernel32.TerminateProcess(handle, 0)
                kernel32.CloseHandle(handle)
    time.sleep(0.5)  # until Windows lets go of the file


def watch(wow_dir, playing, sleep=time.sleep, going=lambda: EXE.exists()):
    """What the task runs: fetches every WATCH_INTERVAL while the game runs, else nothing."""
    log(f"Watching for WoW: Forever in {wow_dir}: prices are fetched every "
        f"{WATCH_INTERVAL // 60} minutes while it runs.")
    while going():
        if playing(wow_dir):
            run(wow_dir)
        sleep(WATCH_INTERVAL)


def schtasks(*args):
    return subprocess.run(["schtasks", *args], capture_output=True, text=True, errors="replace",
                          creationflags=NO_WINDOW)


def task_exists():
    return schtasks("/Query", "/TN", TASK).returncode == 0


def set_auto(on):
    """Adds the task and starts it, or ends and removes it: what went wrong, or None."""
    if not on:
        if task_exists():
            schtasks("/End", "/TN", TASK)
            gone = schtasks("/Delete", "/TN", TASK, "/F")
            if gone.returncode:
                return f"Could not remove the scheduled task:\n{gone.stdout}{gone.stderr}"
        stop_other_copies()
        log("Prices are no longer fetched on their own.")
        return None
    if not EXE.exists():
        return "Not set up yet: open TradewindsUpdater.exe once by double-clicking it."
    user = f"{os.environ.get('USERDOMAIN', '')}\\{os.environ.get('USERNAME', '')}".lstrip("\\")
    xml = HOME / "task.xml"
    xml.write_text(task_xml(EXE, user), encoding="utf-16")
    made = schtasks("/Create", "/TN", TASK, "/XML", str(xml), "/F")
    xml.unlink()
    if made.returncode:
        return f"Could not create the scheduled task:\n{made.stdout}{made.stderr}"
    started = schtasks("/Run", "/TN", TASK)
    if started.returncode:
        return f"Could not start the scheduled task:\n{started.stdout}{started.stderr}"
    return None


def make_shortcut():
    """The Start menu entry that opens the copy in HOME: what went wrong, or None."""
    SHORTCUT.parent.mkdir(parents=True, exist_ok=True)
    script = ("$s = (New-Object -ComObject WScript.Shell).CreateShortcut($env:TW_LINK); "
              "$s.TargetPath = $env:TW_EXE; $s.Description = 'Fetch auction prices for Tradewinds'; $s.Save()")
    made = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command", script],
                          env={**os.environ, "TW_LINK": str(SHORTCUT), "TW_EXE": str(EXE)},
                          capture_output=True, text=True, errors="replace", creationflags=NO_WINDOW)
    return f"Could not add the Start menu entry:\n{made.stdout}{made.stderr}" if made.returncode else None


def setup(wow_dir, zip_file=None):
    """Installs or updates the addon and puts the exe and its Start menu entry in place,
    keeping the task if there is one: (exit code, what happened, whether the zip's Data
    is in place)."""
    try:
        happened, before, now, zip_data = install.ensure_addon(wow_dir, zip_file)
        news = install.news(happened, before, now)
    except (OSError, ValueError, KeyError, zipfile.BadZipFile) as error:
        if install.installed_version(wow_dir) is None:
            return 1, f"Could not install the Tradewinds addon in {wow_dir / ADDON}:\n{error}", False
        zip_data, news = False, f"Could not check for a newer Tradewinds: {error}"
    log(news)
    HOME.mkdir(parents=True, exist_ok=True)
    WOW_DIR_FILE.write_text(str(wow_dir), encoding="utf-8")
    auto = task_exists()
    if not EXE.exists() or Path(sys.executable).resolve() != EXE.resolve():
        if auto:
            schtasks("/End", "/TN", TASK)
        stop_other_copies()
        shutil.copy2(sys.executable, EXE)
    # The task is written again, so a task of an older exe becomes this one's.
    for problem in (make_shortcut(), set_auto(True) if auto else None):
        if problem:
            log(problem)
            news += f"\n\n{problem}"
    return 0, news, zip_data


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
    """Removes the task, the Start menu entry and the folder: what could not be removed."""
    problems = []
    if task_exists():
        schtasks("/End", "/TN", TASK)
        gone = schtasks("/Delete", "/TN", TASK, "/F")
        if gone.returncode:
            problems.append(gone.stdout + gone.stderr)
    stop_other_copies()
    SHORTCUT.unlink(missing_ok=True)
    if not HOME.exists():
        return problems
    if EXE.exists() and Path(sys.executable).resolve() == EXE.resolve():
        # Opened from the Start menu: a running exe cannot remove itself, so everything
        # else goes now and a command line takes the folder once this has closed.
        for path in HOME.iterdir():
            if path.is_dir():
                shutil.rmtree(path)
            elif path != EXE:
                path.unlink()
        subprocess.Popen(["cmd", "/c", f'ping -n 4 127.0.0.1 >nul & rd /s /q "{HOME}"'],
                         creationflags=NO_WINDOW | getattr(subprocess, "DETACHED_PROCESS", 0))
    else:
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


def window(wow_dir, news=None, force=False, then_close=False):
    """Fetches prices and shows what came of it, with the box for fetching on its own, a
    button for a newer release when one is out, and Remove."""
    import threading
    from tkinter import BooleanVar, StringVar, Tk, messagebox, ttk

    root = Tk()
    root.title("Tradewinds")
    root.resizable(False, False)
    frame = ttk.Frame(root, padding=16)
    frame.pack(fill="both")
    head = f"{news}\n\n" if news else ""
    status = StringVar(value=head + "Fetching prices…")
    ttk.Label(frame, textvariable=status, wraplength=400, justify="left").pack(anchor="w")
    auto = BooleanVar(value=task_exists())
    box = ttk.Checkbutton(frame, text="Fetch prices on its own while WoW: Forever runs", variable=auto)
    box.pack(anchor="w", pady=(12, 0))
    buttons = ttk.Frame(frame)
    buttons.pack(fill="x", pady=(12, 0))
    fetch = ttk.Button(buttons, text="Fetch again")
    newer_button = ttk.Button(buttons)
    remove_button = ttk.Button(buttons, text="Remove")
    ttk.Button(buttons, text="Close", command=root.destroy).pack(side="right")
    remove_button.pack(side="right", padx=(0, 8))
    fetch.pack(side="left")
    ttk.Label(frame, text="Data by Umbral Market · umbralmarket.com/forever", foreground="grey").pack(
        anchor="w", pady=(12, 0))

    def background(job, finish):
        """Runs job off the window's thread, then finish with what it returned."""
        for button in (fetch, newer_button, remove_button):
            button.state(["disabled"])
        result = []

        def work():
            try:
                result.append(job())
            except Exception:
                log(traceback.format_exc())
                result.append(None)
        threading.Thread(target=work, daemon=True).start()

        def poll():
            if not result:
                root.after(150, poll)
                return
            for button in (fetch, newer_button, remove_button):
                button.state(["!disabled"])
            finish(result[0])
        poll()

    def do_fetch(force=False, first=False):
        status.set(head + "Fetching prices…")

        def job():
            return summary(*run(wow_dir, force)), newer_release(wow_dir)

        def finish(result):
            text, newer = result or (f"Something went wrong; see {LOG}.", None)
            status.set(head + text + (f"\n\nTradewinds {newer[1]} is out; you have {newer[0]}." if newer else ""))
            if newer:
                newer_button.config(text=f"Install {newer[1]}", command=do_install)
                newer_button.pack(side="left", padx=(8, 0))
            if first and then_close:
                root.destroy()
        background(job, finish)

    def do_install():
        status.set(head + "Installing…")

        def job():
            happened, before, now, _zip_data = install.ensure_addon(wow_dir)
            return install.news(happened, before, now)

        def finish(news):
            nonlocal head
            newer_button.pack_forget()
            head = f"{news or f'Could not install; see {LOG}.'}\n\n"
            status.set(head.rstrip())
        background(job, finish)

    def toggle():
        problem = set_auto(auto.get())
        if problem:
            log(problem)
            messagebox.showerror("Tradewinds", problem, parent=root)
        auto.set(task_exists())

    def do_remove():
        if not messagebox.askyesno("Tradewinds", "Remove the price updater? The addon stays in the game.",
                                   parent=root):
            return
        problems = remove()
        if problems:
            messagebox.showerror("Tradewinds", "Could not remove everything:\n" + "\n".join(problems), parent=root)
        else:
            messagebox.showinfo("Tradewinds", "Removed. The addon keeps the prices it has.", parent=root)
        root.destroy()

    box.config(command=toggle)
    fetch.config(command=do_fetch)
    remove_button.config(command=do_remove)
    do_fetch(force, first=True)
    root.mainloop()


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
    parser = argparse.ArgumentParser(description="Prices for the Tradewinds addon.")
    parser.add_argument("--run", action="store_true", help="fetch prices once, without the window")
    parser.add_argument("--watch", action="store_true", help="fetch every 2 minutes while the game runs")
    parser.add_argument("--setup", action="store_true", help="set up, even when set up already")
    parser.add_argument("--auto", choices=("on", "off"), help="fetch prices on its own while the game runs")
    parser.add_argument("--remove", action="store_true",
                        help="remove the task, the Start menu entry and the folder")
    parser.add_argument("--is-playing", action="store_true", help="exit 0 while the game runs, else 1")
    parser.add_argument("--wow-dir", help="the game's _forever_ folder")
    parser.add_argument("--zip", help="install this release zip, not the newest release")
    parser.add_argument("--quiet", action="store_true", help="no window or dialogs; see updater.log")
    parser.add_argument("--then-close", action="store_true", help="close the window after its first fetch")
    args = parser.parse_args()

    def say(message, kind="showinfo"):
        log(message)
        return None if args.quiet else dialog(kind, message)

    saved = args.wow_dir or saved_wow_dir()
    if args.run or args.watch or args.is_playing:
        if not saved:
            log("No game folder saved: open TradewindsUpdater.exe once by double-clicking it.")
            return 2
        if args.is_playing:
            return 0 if game_running(Path(saved)) else 1
        if args.watch:
            watch(Path(saved), game_running)
            return 0
        return run(Path(saved))[0]

    if args.remove:
        problems = remove()
        if problems:
            say("Could not remove everything:\n" + "\n".join(problems), "showerror")
            return 1
        # Not logged: the log would make the folder just removed again.
        if not args.quiet:
            dialog("showinfo", "Removed. The addon keeps the prices it has.")
        return 0

    if args.auto:
        problem = set_auto(args.auto == "on")
        if problem:
            say(problem, "showerror")
        return 1 if problem else 0

    # Opened from the Start menu, it only fetches; opened from a download (or the first
    # time), it sets up too, which updates the addon and the copy in HOME.
    in_home = EXE.exists() and Path(sys.executable).resolve() == EXE.resolve()
    news, zip_data = None, False
    if args.setup or not in_home or not (saved and Path(saved).is_dir()):
        if not getattr(sys, "frozen", False):
            sys.exit("Setting up needs the built TradewindsUpdater.exe, not this script.")
        wow_dir = Path(args.wow_dir) if args.wow_dir else find_wow_dir(
            candidates(saved, registry_install_path(), drives()))
        if wow_dir is None and not args.quiet:
            picked = dialog("pick", "Where is World of Warcraft's _forever_ folder?")
            wow_dir = Path(picked) if picked else None
            if wow_dir and (wow_dir / "_forever_").is_dir():
                wow_dir = wow_dir / "_forever_"
        if wow_dir is None:
            say("No _forever_ folder found or chosen.", "showerror")
            return 1
        code, news, zip_data = setup(wow_dir, args.zip)
        if code:
            say(news, "showerror")
            return code
    else:
        wow_dir = Path(saved)

    # Prices the zip carried are the release day's; the updater would call them current
    # when its cache is, so it is told to write them again.
    if args.quiet:
        return run(wow_dir, force=zip_data)[0]
    window(wow_dir, news, force=zip_data, then_close=args.then_close)
    return 0


if __name__ == "__main__":
    sys.exit(main())
