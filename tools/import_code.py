"""Gives the app all lamps from devices.json, including their local keys.

    .venv/bin/python tools/import_code.py          show a QR code in a window, to scan with the iPhone
    .venv/bin/python tools/import_code.py --copy   put it on the Simulator's clipboard, to paste in the app

The code is not printed or written to a file. Anyone who sees it can control the lamps, so close
the window afterwards; it also closes by itself after three minutes.
"""
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
BUNDLE_ID = "dev.lampcontrol.LampControl"


def import_code():
    devices = json.loads((ROOT / "devices.json").read_text())
    lamps = [{"id": d["id"], "key": d["key"], "name": d["name"]} for d in devices if d.get("key")]
    return json.dumps({"type": "lampcontrol", "version": 1, "lamps": lamps}, separators=(",", ":"))


def simulator():
    """The running simulator that has the app. Others, such as those of other projects, must not get the keys."""
    listing = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "booted", "-j"], capture_output=True, text=True, check=True).stdout
    found = [
        device["udid"] for devices in json.loads(listing)["devices"].values() for device in devices
        if subprocess.run(["xcrun", "simctl", "get_app_container", device["udid"], BUNDLE_ID],
                          capture_output=True).returncode == 0]
    if len(found) != 1:
        sys.exit(f"Expected one running simulator with the app, found {len(found)}.")
    return found[0]


if __name__ == "__main__":
    if "--copy" in sys.argv:
        # Straight to the Simulator: syncing the Mac's clipboard is unreliable and would expose the keys there.
        subprocess.run(["xcrun", "simctl", "pbcopy", simulator()], input=import_code(), text=True, check=True)
        print("Copied to the Simulator. Tap + and then Paste in the app.")
    else:
        script = pathlib.Path(__file__).with_name("import_code.swift")
        sys.exit(subprocess.run(["swift", script], input=import_code(), text=True).returncode)
