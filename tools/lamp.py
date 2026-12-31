"""Shared helper: opens one lamp from devices.json. Never prints the local key.

Uses the first lamp in the file, or the one whose device ID is in the environment variable LAMP_ID.
"""
import json
import os
import pathlib

import tinytuya

ROOT = pathlib.Path(__file__).resolve().parent.parent


def load(dev_id=None):
    dev_id = dev_id or os.environ.get("LAMP_ID")
    devices = json.loads((ROOT / "devices.json").read_text())
    return next(d for d in devices if d.get("key") and dev_id in (None, d["id"]))


def connect(dev_id=None, version=3.5):
    info = load(dev_id)
    ip = tinytuya.find_device(info["id"])["ip"]
    if not ip:
        raise SystemExit("The lamp was not found in this network.")
    d = tinytuya.Device(info["id"], ip, info["key"], version=version)
    d.set_socketTimeout(4)
    d.set_socketRetryLimit(2)
    d.set_socketPersistent(True)
    return d
