"""Starts the installed debug app in the running Simulator with all lamps from devices.json.

The keys go to the app through the environment: they are not printed, shown in the process
arguments or stored, and lamps saved in the app are left alone.
Usage: .venv/bin/python tools/run_simulator.py [simulator UDID]
"""
import os
import subprocess
import sys

from import_code import BUNDLE_ID, import_code, simulator

target = sys.argv[1] if len(sys.argv) > 1 else simulator()
subprocess.run(
    ["xcrun", "simctl", "launch", "--terminate-running-process", target, BUNDLE_ID],
    env=os.environ | {"SIMCTL_CHILD_LAMP_IMPORT": import_code()}, check=True)
