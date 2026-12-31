# Lamp Control

An unofficial iPhone app that controls Tuya / Smart Life Wi-Fi lamps directly over your local network, without the cloud.

It needs iOS 26 and has only been tested with the Lanmonlily RGBICW floor lamp (Tuya protocol 3.5). Other lamps may
work if they use the same protocol and data points, which are listed in `PHASE1.md`.

- `LampControl/`: the SwiftUI app. Lamps are controlled by room; color presets are shared by all rooms. The list of lamps is in the user defaults, their local keys
  only in the Keychain.
- `LampControls/`: the extension with the Control Center button. The button's action runs in the app.
- `TuyaLAN/`: Swift package with the LAN protocol, tested against TinyTuya's output.
- `tools/`: Python scripts. `import_code.py` shows the QR code that adds all lamps to the app;
  `generate_vectors.py` rewrites the package's test data; `run_simulator.py` starts the debug app with
  the lamps from `devices.json`, without storing their keys.
- Debug builds started with the environment variable `LAMP_DEMO=1` show made-up lamps and send nothing.
- `PHASE1.md`: the lamp's data points, as verified on the real lamp.

## Rooms

Lamps start in the room named in Smart Life ("Bedroom | Lamp Left"). Under **Settings** (the gear), rooms can be
added, renamed, reordered and deleted, and lamps moved between them.

Every room shows the presets used most in it first; Siri and commands count too. The order changes only while the app
is not on screen. **Most Used First** in the settings turns this off.

## Gradients

Under **Gradient** and **Moving**, a lamp shows two or three colors that blend into each other. The link between the lamps
gives all of them the same gradient, or each its own. The lamps blend and move the colors themselves, so this also works
while the app is closed. They don't report gradients: the app shows the one it sent last until a lamp reports another
color or mode, so a gradient made in another app is not recognized.

## Siri

Siri must be set to English. Phrases contain the app's name, "Lamp Control" (also "Lamp" or "Lamps"):

- "Turn on Living Room with Lamp Control", "Turn off Living Room with Lamp Control", "Only Living Room with Lamp Control"
- "Set Living Room to Candle with Lamp Control", with every preset
- "Dim Living Room with Lamp Control" (Siri asks for the percentage), "Turn everything off with Lamp Control"
- "Toggle the lights with Lamp Control" turns everything off or, if nothing is on, the lamps back on that were on last,
  like the button at the bottom of the home screen
- your own commands: "Movie Night with Lamp Control"

Commands are made under **Settings**. Each has a name, optional other names, an answer, and for every room: leave it,
turn it off, or turn it on with a preset, a brightness, or both. To leave out the app's name, make a shortcut in the
Shortcuts app and give it the phrase as its name.

Siri also works while the iPhone is locked, so the keys can be read from the Keychain once the iPhone has been
unlocked after a restart.

## Control Center

The control "All Lamps" does the same as the button at the bottom of the home screen, without opening the app. It can
also be put on the Lock Screen and the Action button. It shows whether any lamp was on when the app last reached the
lamps, so changes made with other apps appear only after the app or the control has been used again.

## Adding lamps

[Connect your lamps](docs/connect.md) explains it without technical terms, and
[these instructions](docs/connect-with-ai.md) are for an AI assistant that helps with it. The app contains both, under
**+** and **How to Connect**.

For all lamps at once, with this repository on a Mac:

1. Get the keys: run `.venv/bin/python -m tinytuya wizard` in this folder, which writes `devices.json`.
2. Run `.venv/bin/python tools/import_code.py` and scan the code in the app under **+**.

A lamp gets a new key when it is paired again; repeat both steps then. The app finds the lamps by trying
their keys on every device in the Wi-Fi network that has TCP port 6668 open.

## Development

`LampControl.xcodeproj` is generated: edit `project.yml` and run `xcodegen`.

`devices.json`, `tinytuya.json`, `tuya-raw.json` and `snapshot.json` contain secrets or device data and
must stay out of Git (see `.gitignore`).

Lamp Control is an independent project. It is not made, supported or approved by Tuya or Smart Life, whose names belong
to their owners. They appear here only to say which lamps the app works with.
