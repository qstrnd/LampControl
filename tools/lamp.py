"""Shared helper: opens one lamp using devices.json. Never prints the local key."""
import json
import pathlib

import tinytuya

ROOT = pathlib.Path(__file__).resolve().parent.parent
IPS = {"bf00000000000000000000": "192.168.1.80"}  # TV Left
TV_LEFT = "bf00000000000000000000"


def load(dev_id=TV_LEFT):
    devices = json.loads((ROOT / "devices.json").read_text())
    return next(d for d in devices if d["id"] == dev_id)


def connect(dev_id=TV_LEFT, version=3.5):
    info = load(dev_id)
    d = tinytuya.Device(dev_id, IPS[dev_id], info["key"], version=version)
    d.set_socketTimeout(4)
    d.set_socketRetryLimit(2)
    d.set_socketPersistent(True)
    return d
