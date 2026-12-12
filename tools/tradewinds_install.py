"""Installs or updates the Tradewinds addon from its newest release and fetches its
prices once; on Linux it can also fetch them on its own while the game runs, with a
systemd user timer. One file, so it can be run straight from the release:

  curl -fsSL https://github.com/WolffM/hadoku-tradewinds/releases/latest/download/tradewinds-install.py | python3 -
  ... | python3 - --wow-dir "/path/to/_forever_"    if the game is not found
  ... | python3 - --auto                            also fetch every 2 minutes while the game runs
  ... | python3 - --remove                          stop that; the addon stays

Run again, it fetches prices again and updates the addon to the newest release. A
copy installed from the source (its version still reads @project-version@) is left as
it is.
TradewindsUpdater.exe uses the same functions on Windows (tools/windows_updater.py).
"""

import argparse
import glob
import io
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path, PurePosixPath
from urllib.request import Request, urlopen

LATEST = "https://github.com/WolffM/hadoku-tradewinds/releases/latest/download"
USER_AGENT = "Tradewinds-installer (+https://github.com/WolffM/hadoku-tradewinds)"
ADDON = Path("Interface", "AddOns", "Tradewinds")
RELEASED = re.compile(r"^v\d+(\.\d+)*$")
TIMER = "tradewinds-prices.timer"
SERVICE = "tradewinds-prices.service"

# Wine prefixes (folders holding drive_c) under a home or a mounted drive: Lutris and
# plain Wine, Steam's Proton (compatdata/<id>/pfx, also in a library of its own), Bottles.
PREFIXES = (
    ".wine", "*", "*/*", "*/pfx", "*/*/pfx",
    "*/compatdata/*/pfx", "*/*/compatdata/*/pfx",
    "*/steamapps/compatdata/*/pfx", "*/*/steamapps/compatdata/*/pfx",
    ".local/share/Steam/steamapps/compatdata/*/pfx",
    ".var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/compatdata/*/pfx",
    ".local/share/bottles/bottles/*",
    ".var/app/com.usebottles.bottles/data/bottles/bottles/*",
)


def download(url):
    with urlopen(Request(url, headers={"User-Agent": USER_AGENT}), timeout=120) as response:
        return response.read()


def latest_version():
    return json.loads(download(f"{LATEST}/release.json"))["releases"][0]["version"]


def installed_version(wow_dir):
    """The installed addon's version: None when there is none, "" when its TOC names none."""
    toc = Path(wow_dir) / ADDON / "Tradewinds.toc"
    if not toc.is_file():
        return None
    match = re.search(r"^## Version:\s*(\S+)", toc.read_text(encoding="utf-8", errors="replace"), re.M)
    return match.group(1) if match else ""


def check_zip(archive):
    """Refuses a zip holding anything but a Tradewinds folder with its TOC."""
    names = archive.namelist()
    for name in names:
        parts = PurePosixPath(name).parts
        if (name.startswith("/") or "\\" in name or ":" in name or not parts
                or parts[0] != "Tradewinds" or ".." in parts):
            raise ValueError(f"the zip holds {name!r}, outside a Tradewinds folder")
    if "Tradewinds/Tradewinds.toc" not in names:
        raise ValueError("the zip holds no Tradewinds/Tradewinds.toc")


def unpack(zip_file, addons):
    """Puts a release zip's Tradewinds folder in addons, in place of the one there. The
    Data folder already there is kept: it is the updater's, and newer than the zip's.
    Returns True when the zip's own Data is what the addon now has."""
    addons = Path(addons)
    addons.mkdir(parents=True, exist_ok=True)
    target = addons / "Tradewinds"
    with zipfile.ZipFile(zip_file) as archive:
        check_zip(archive)
        staging = Path(tempfile.mkdtemp(prefix=".Tradewinds-", dir=addons))
        archive.extractall(staging)
    new, old = staging / "Tradewinds", staging / "old"
    kept_data = False
    try:
        if target.exists():
            target.rename(old)
        if (old / "Data").is_dir():
            shutil.rmtree(new / "Data", ignore_errors=True)
            (old / "Data").rename(new / "Data")
            kept_data = True
        new.rename(target)
    except BaseException:
        # Put back what was there; the staging folder is kept if that fails too.
        try:
            if kept_data:
                (new / "Data").rename(old / "Data")
            if old.exists() and not target.exists():
                old.rename(target)
        except OSError:
            print(f"Could not put the old addon back: it is in {old}", file=sys.stderr)
            raise
        shutil.rmtree(staging, ignore_errors=True)
        raise
    shutil.rmtree(staging, ignore_errors=True)
    return not kept_data


def ensure_addon(wow_dir, zip_file=None):
    """Installs the newest release, or the given zip, unless it is installed already.
    Returns (what happened, version before, version now, whether the zip's Data is in
    place): "installed", "updated", "current", or "source" for a copy not from a
    release, which is left alone unless a zip is given."""
    before = installed_version(wow_dir)
    if zip_file is None:
        if before is not None and not RELEASED.match(before):
            return "source", before, before, False
        if before == latest_version():
            return "current", before, before, False
        zip_file = io.BytesIO(download(f"{LATEST}/Tradewinds.zip"))
    zip_data = unpack(zip_file, Path(wow_dir) / ADDON.parent)
    return ("installed" if before is None else "updated"), before, installed_version(wow_dir), zip_data


def news(happened, before, now):
    """What ensure_addon did, said to a player."""
    if happened == "installed":
        return f"Installed Tradewinds {now}. Restart the game if it is running, so it finds the addon."
    if happened == "updated":
        return f"Updated Tradewinds from {before} to {now}. Restart the game if it is running."
    if happened == "source":
        return f"Tradewinds {before} is a copy from the source, so it is left as it is."
    return f"Tradewinds {now} is the newest release."


# Linux from here on.

def config_dir():
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")


def mounts(user):
    return ["/mnt", *glob.glob("/mnt/*"), *glob.glob(f"/media/{glob.escape(user)}/*"),
            *glob.glob(f"/run/media/{glob.escape(user)}/*"), *glob.glob("/media/*")]


def linux_candidates(roots):
    """_forever_ folders in a Wine prefix under any of the roots, each once."""
    found, seen = [], set()
    for root in roots:
        for prefix in PREFIXES:
            for program_files in ("Program Files (x86)", "Program Files"):
                pattern = os.path.join(glob.escape(str(root)), prefix, "drive_c", program_files,
                                       "World of Warcraft", "_forever_")
                for path in sorted(glob.glob(pattern)):
                    real = os.path.realpath(path)
                    if os.path.isdir(path) and real not in seen:
                        seen.add(real)
                        found.append(Path(path))
    return found


def units(python, updater, wow_dir):
    """The systemd user service and timer: the addon's own updater every two minutes,
    which does nothing unless the game is running."""
    def quoted(text):
        escaped = str(text).replace("\\", "\\\\").replace('"', '\\"').replace("%", "%%").replace("$", "$$")
        return f'"{escaped}"'
    service = f"""[Unit]
Description=Tradewinds: fetch WoW Forever auction prices from Umbral Market

[Service]
Type=oneshot
ExecStart={quoted(python)} -B {quoted(updater)} --wow-dir {quoted(wow_dir)} --if-playing
"""
    timer = """[Unit]
Description=Tradewinds: check for new auction prices while WoW: Forever runs

[Timer]
OnCalendar=*:00/2
AccuracySec=30s

[Install]
WantedBy=timers.target
"""
    return service, timer


def systemctl(*args):
    return subprocess.run(["systemctl", "--user", *args], capture_output=True, text=True)


def has_systemd():
    return shutil.which("systemctl") is not None and systemctl("show-environment").returncode == 0


def timer_installed():
    return (config_dir() / "systemd" / "user" / TIMER).is_file()


def remove_timer():
    unit_dir = config_dir() / "systemd" / "user"
    if has_systemd():
        systemctl("disable", "--now", TIMER)
    for name in (TIMER, SERVICE):
        (unit_dir / name).unlink(missing_ok=True)
    if has_systemd():
        systemctl("daemon-reload")
    print("Tradewinds no longer fetches prices on its own. The addon stays in the game's AddOns folder.")


def find_game(given):
    if given:
        return Path(given).expanduser(), None
    saved = config_dir() / "tradewinds" / "wow_dir"
    if saved.is_file() and Path(saved.read_text(encoding="utf-8").strip()).is_dir():
        return Path(saved.read_text(encoding="utf-8").strip()), None
    print("Looking for WoW: Forever...")
    user = os.environ.get("USER") or Path.home().name
    found = linux_candidates([Path.home(), *mounts(user)])
    if len(found) == 1:
        return found[0], None
    again = 'Say which: run it again ending in  python3 - --wow-dir "/path/to/World of Warcraft/_forever_"'
    if found:
        return None, "More than one WoW: Forever install was found:\n  " + "\n  ".join(map(str, found)) + "\n" + again
    return None, "WoW: Forever's _forever_ folder was not found.\n" + again


def main(argv=None):
    parser = argparse.ArgumentParser(description="Install Tradewinds and fetch its prices.")
    parser.add_argument("--wow-dir", help="the game's _forever_ folder")
    parser.add_argument("--zip", help="install this release zip instead of downloading the newest")
    parser.add_argument("--auto", action="store_true",
                        help="also fetch prices every 2 minutes while the game runs (a systemd user timer)")
    parser.add_argument("--remove", action="store_true", help="stop fetching prices on its own")
    args = parser.parse_args(argv)
    # In order with what the updater prints, also when piped.
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(line_buffering=True)

    if args.remove:
        remove_timer()
        return 0

    wow_dir, problem = find_game(args.wow_dir)
    if problem:
        print(problem, file=sys.stderr)
        return 2
    if not wow_dir.is_dir():
        print(f"No such folder: {wow_dir}", file=sys.stderr)
        return 2
    print(f"WoW: Forever is in {wow_dir}")

    try:
        happened, before, now, zip_data = ensure_addon(wow_dir, args.zip)
    except (OSError, ValueError, KeyError, zipfile.BadZipFile) as error:
        print(f"Could not install the addon: {error}", file=sys.stderr)
        return 1
    print(news(happened, before, now))

    saved = config_dir() / "tradewinds"
    saved.mkdir(parents=True, exist_ok=True)
    (saved / "wow_dir").write_text(f"{wow_dir}\n", encoding="utf-8")

    updater = wow_dir / ADDON / "Updater" / "update_prices.py"
    if not updater.is_file():
        print(f"No updater in {updater.parent}: this copy of the addon cannot fetch prices.", file=sys.stderr)
        return 1
    # Prices the zip carried are the release day's; the updater would call them current
    # when its cache is, so it is told to write them again.
    fetch = [sys.executable, "-B", str(updater), "--wow-dir", str(wow_dir)] + (["--force"] if zip_data else [])
    fetched = subprocess.run(fetch).returncode
    print("Prices fetched." if fetched == 0 else "The first fetch of prices failed; see above.")

    # Once chosen, fetching on its own stays on when this is run again, as to update.
    if not (args.auto or timer_installed()):
        print("For newer prices later, run this same line again. Type /reload in game to load them.")
        return fetched
    if not has_systemd():
        print("No systemd user session here, so prices are not fetched on their own. Run this every few\n"
              f"minutes (cron, for one): {shlex.join(fetch[:5])} --if-playing")
        return fetched
    unit_dir = config_dir() / "systemd" / "user"
    unit_dir.mkdir(parents=True, exist_ok=True)
    service, timer = units(sys.executable, updater, wow_dir)
    (unit_dir / SERVICE).write_text(service, encoding="utf-8")
    (unit_dir / TIMER).write_text(timer, encoding="utf-8")
    for step in (("daemon-reload",), ("enable", "--now", TIMER), ("restart", TIMER)):
        done = systemctl(*step)
        if done.returncode:
            print(f"systemctl --user {' '.join(step)} failed: {done.stderr.strip()}", file=sys.stderr)
            return 1
    print("While WoW: Forever runs, prices are checked every 2 minutes. Type /reload in game to load new ones.")
    return fetched


if __name__ == "__main__":
    sys.exit(main())
