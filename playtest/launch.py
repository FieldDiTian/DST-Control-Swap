"""macOS offline DST launcher for the Control Swap tests."""
from contextlib import ExitStack
from pathlib import Path
import fcntl
import os
import plistlib
import re
import shutil
import signal
import socket
import subprocess

PROJECT = Path(__file__).resolve().parents[1]
STEAM = Path.home() / "Library/Application Support/Steam"
KLEI = Path.home() / "Documents/Klei"
GAME = "dontstarve_steam"
DEDICATED = "dontstarve_dedicated_server_nullrenderer"


def installed_game():
    if "DST_APP" in os.environ:
        candidates = [Path(os.environ["DST_APP"]).expanduser()]
    else:
        libraries = [STEAM]
        config = STEAM / "steamapps/libraryfolders.vdf"
        if config.exists():
            libraries.extend(Path(p) for p in re.findall(r'"path"\s+"([^"]+)"', config.read_text()))
        candidates = [p / "steamapps/common/Don't Starve Together/dontstarve_steam.app" for p in libraries]
    for app in candidates:
        if all((app / "Contents/MacOS" / exe).is_file() for exe in (GAME, DEDICATED)):
            return app.resolve()
    raise RuntimeError("找不到 Steam 游戏和专用服。Set DST_APP to the installed game .app.")


def free_port(exclude=(), locks=None, cache=None, *, use_requested=True, span=3):
    requested = os.environ.get("DST_TEST_PORT") if use_requested else None
    if requested and (not requested.isdigit() or not 10998 <= int(requested) <= 11018):
        raise RuntimeError("DST_TEST_PORT must be between 10998 and 11018.")
    for port in ([int(requested)] if requested else [11013, 11016, *range(10998, 11019)]):
        ports = range(port, port + span)
        if any(p in exclude for p in ports):
            continue
        with ExitStack() as stack, ExitStack() as reserved:
            try:
                for p in ports:
                    if locks is not None:
                        lock = reserved.enter_context((cache / f"lan-{p}.lock").open("a"))
                        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    sock = stack.enter_context(socket.socket(socket.AF_INET, socket.SOCK_DGRAM))
                    sock.bind(("", p))
            except OSError:
                continue
            if locks is not None:
                locks.enter_context(reserved.pop_all())
            return port
    raise RuntimeError("隔离测试端口已占用。No free LAN port group.")


def dedicated_bundle(app, run):
    # Give the headless process its own identity and mods directory so macOS
    # can run the stock Steam client alongside it.
    contents = app / "Contents"
    private = run / "SwapDedicated.app/Contents"
    (private / "MacOS").mkdir(parents=True)
    (private / "mods").mkdir()
    for directory in ("Library", "Resources"):
        (private / directory).symlink_to(contents / directory, target_is_directory=True)
    # DST resolves ../mods from data. Share the assets inside that directory.
    (private / "data").mkdir()
    for source in (contents / "data").iterdir():
        (private / "data" / source.name).symlink_to(source, target_is_directory=source.is_dir())
    for binary in (DEDICATED, "dst_crashreporter"):
        shutil.copy2(contents / "MacOS" / binary, private / "MacOS" / binary)
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    info.update(CFBundleIdentifier="local.dst.swapdedicated", CFBundleName="SwapDedicated",
                CFBundleExecutable=DEDICATED, LSBackgroundOnly=True)
    (private / "Info.plist").write_bytes(plistlib.dumps(info))
    (private / "mods/modsettings.lua").touch()
    subprocess.run(["codesign", "--force", "--sign", "-", str(private.parent)], check=True)
    return private.parent


def command(process, lua):
    process.stdin.write(lua + "\n")
    process.stdin.flush()


def close_observer(process):
    if process.poll() is None:
        try:
            command(process, "RequestShutdown()")
            process.wait(timeout=8)
        except (BrokenPipeError, subprocess.TimeoutExpired):
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=10)
    process.stdin.close()


def contents(path):
    return path.read_text(errors="replace") if path.is_file() else ""


def stop_server(server, grace=15):
    if server.poll() is None:
        try:
            server.stdin.write("c_shutdown(true)\n")
            server.stdin.flush()
            server.wait(timeout=grace)
        except (BrokenPipeError, subprocess.TimeoutExpired):
            if server.poll() is None:
                try:
                    os.killpg(server.pid, signal.SIGTERM)
                except ProcessLookupError:
                    return
                try:
                    server.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()


def observer_profile(run):
    profile = run / "observer"
    profile.mkdir(exist_ok=True)
    # This preference is per Steam user even in an offline LAN session.
    users = {p.name for folder in (STEAM / "userdata", KLEI / "DoNotStarveTogether")
             if folder.exists() for p in folder.iterdir() if p.name.isdigit()}
    logins = STEAM / "config/loginusers.vdf"
    if logins.is_file():
        users.update(str(int(uid) & 0xffffffff) for uid in
                     re.findall(r'"(\d{17})"\s*\{', logins.read_text()))
    for user in users:
        config = profile / "DoNotStarveTogether" / user
        config.mkdir(parents=True, exist_ok=True)
        (config / "client.ini").write_text("[MISC]\nconsole_enabled = true\nwarn_mods_enabled = false\n")
    accepted = KLEI / "Agreements/DoNotStarveTogether"
    if accepted.is_dir() and not (profile / "Agreements/DoNotStarveTogether").exists():
        shutil.copytree(accepted, profile / "Agreements/DoNotStarveTogether")
    if subprocess.run(["pgrep", "-qx", "steam_osx"]).returncode:
        subprocess.run(["open", "-g", "-a", "Steam"], check=True)
    return profile
