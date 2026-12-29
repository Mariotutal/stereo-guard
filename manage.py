#!/usr/bin/env python3
"""Build, install, inspect, or remove the per-user microphone helper."""
import argparse
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys

LABEL = "local.zonevibe.micguard"
ROOT = Path(__file__).resolve().parent


def paths(home):
    folder = home / "Library/Application Support/ZoneVibeMicGuard"
    agent = home / f"Library/LaunchAgents/{LABEL}.plist"
    return folder, agent


def run(*args):
    subprocess.run([str(arg) for arg in args], check=True)


def loaded():
    return subprocess.run(
        ["launchctl", "print", f"gui/{os.getuid()}/{LABEL}"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    ).returncode == 0


def install(home, stage_only):
    build = ROOT / ".build"
    build.mkdir(exist_ok=True)
    binary = build / "micguard"
    run("xcrun", "swiftc", ROOT / "Sources/MicGuard.swift", "-framework", "CoreAudio", "-o", binary)
    folder, agent = paths(home)
    if not stage_only and loaded():
        run("launchctl", "bootout", f"gui/{os.getuid()}/{LABEL}")
    folder.mkdir(parents=True, exist_ok=True)
    agent.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(binary, folder / "micguard")
    shutil.copy2(ROOT / "Sources/MicGuard.swift", folder / "MicGuard.swift")
    shutil.copy2(ROOT / "README.md", folder / "README.md")
    (folder / "micguard").chmod(0o755)
    config = {
        "Label": LABEL,
        "ProgramArguments": [str(folder / "micguard")],
        "RunAtLoad": True,
        "KeepAlive": True,
        "ThrottleInterval": 10,
        "ProcessType": "Background",
        "StandardOutPath": str(folder / "helper.log"),
        "StandardErrorPath": str(folder / "error.log"),
    }
    with agent.open("wb") as stream:
        plistlib.dump(config, stream)
    agent.chmod(0o644)
    if stage_only:
        print(f"Staged at {home}; no login service activated.")
    else:
        run("launchctl", "bootstrap", f"gui/{os.getuid()}", agent)
        print("Installed and activated. Starts automatically at user login.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["install", "status", "uninstall"])
    parser.add_argument("--stage-root", type=Path, help="Install into a test home without activating launchd")
    args = parser.parse_args()
    if sys.platform != "darwin":
        parser.error("This helper requires macOS.")
    if args.stage_root and args.action != "install":
        parser.error("--stage-root is only supported for install")
    if os.geteuid() == 0:
        parser.error("Run as your normal user, without sudo.")
    home = args.stage_root.expanduser().resolve() if args.stage_root else Path.home()
    folder, agent = paths(home)
    if args.action == "install":
        install(home, args.stage_root is not None)
    elif args.action == "status":
        run(folder / "micguard", "--status")
        run("launchctl", "print", f"gui/{os.getuid()}/{LABEL}")
    else:
        if loaded():
            run("launchctl", "bootout", f"gui/{os.getuid()}/{LABEL}")
        agent.unlink(missing_ok=True)
        if folder.exists():
            shutil.rmtree(folder)
        print("Uninstalled. Current microphone selection was not changed.")


if __name__ == "__main__":
    main()
