# Development

`LampControl.xcodeproj` is generated: edit `project.yml` and run `xcodegen`.

`devices.json`, `tinytuya.json`, `tuya-raw.json` and `snapshot.json` contain secrets or device data and
must stay out of Git (see `.gitignore`).

## Run it on your iPhone

App IDs belong to one Apple developer account, so use your own:

1. In `project.yml`, replace the `DEVELOPMENT_TEAM` with yours.
2. In the whole project, replace `com.qstrnd` with a prefix of your own, for example `com.example`.
3. Run `xcodegen`, open `LampControl.xcodeproj` in Xcode, choose your iPhone and click **Run**.

## Contents

- `LampControl/`: the SwiftUI app. Lamps are controlled by room; color presets are shared by all rooms. The list of lamps
  is in the user defaults, their local keys only in the Keychain.
- `LampControls/`: the extension with the Control Center button. The button's action runs in the app.
- `TuyaLAN/`: Swift package with the LAN protocol, tested against TinyTuya's output.
- `tools/`: Python scripts. `import_code.py` shows the QR code that adds all lamps to the app;
  `generate_vectors.py` rewrites the package's test data; `run_simulator.py` starts the debug app with
  the lamps from `devices.json`, without storing their keys.
- Debug builds started with the environment variable `LAMP_DEMO=1` show made-up lamps and send nothing.
- [lamp-data-points.md](lamp-data-points.md): the lamp's data points, as verified on the real lamp.

## Python tools

```bash
python3 -m venv .venv
.venv/bin/pip install -r tools/requirements.txt
```

## Import all lamps at once

With this repository on a Mac:

1. Get the keys: run `.venv/bin/python -m tinytuya wizard` in this folder, which writes `devices.json`.
2. Run `.venv/bin/python tools/import_code.py` and scan the code in the app under **+**.

A lamp gets a new key when it is paired again; repeat both steps then. The app finds the lamps by trying
their keys on every device in the Wi-Fi network that has TCP port 6668 open.
