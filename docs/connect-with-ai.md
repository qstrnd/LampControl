# Connect lamps to Lamp Control: instructions for an AI assistant

Help the user add their Smart Life (Tuya) lamps to the iPhone app Lamp Control. Assume that the user is not
technical: give one step at a time, in plain words, and wait until it is done. If you can only chat, use the
website route. If you can run commands on the user's computer, use the script route when there are several lamps.

## Rules

- The lamps' local keys and the Tuya Access Secret are secrets. Never ask for them, read them, print them or
  repeat them. Don't open `devices.json`, `tinytuya.json`, `tuya-raw.json` or `snapshot.json`, and don't read the
  output of the commands that the user runs in steps 4 and 5 below. Don't take screenshots that show a key.
- The user signs in, solves CAPTCHAs and types all secrets themselves. Ask before you accept terms or authorize
  services for them.
- Use only the user's own account and lamps.

## Link Smart Life (both routes)

1. The lamps must already work in the Smart Life app. The user creates a free account on
   https://platform.tuya.com. An account type can be skipped.
2. **Cloud › Create Cloud Project**: industry and development method **Smart Home**, and the data center of the
   user's Smart Life region (most of Europe: Central Europe). Authorize **IoT Core** and
   **Authorization Token Management**.
3. In the project, **Devices › Link App Account › Add App Account** shows a QR code. The user scans it in Smart
   Life under **Me**, with the scan button at the top. If asked, choose **Automatic** and **Read Only**. The lamps
   must then be listed. If the list is empty, the data center is wrong: make a project in another one.

## Website route

For each lamp, the user copies its **Device ID** from the list, opens **Cloud › API Explorer › Device Management ›
Query Device Details**, submits the ID and finds `local_key` (16 characters) in the answer. In Lamp Control they
tap **+**, then **Add One Lamp by Hand**, and enter the name, key and device ID. The IP address stays empty.

## Script route

Needs Python 3.9 or newer.

1. Make a new, empty folder outside any Git repository or synced folder, and create a virtual environment in it:
   `python3 -m venv .venv`
2. Install the tools: `.venv/bin/pip install tinytuya qrcode` (Windows: `.venv\Scripts\pip`)
3. Save this as `show_code.py` in the folder:

   ```python
   import json, qrcode
   devices = json.load(open("devices.json", encoding="utf-8"))
   lamps = [{"id": d["id"], "key": d["key"], "name": d["name"]} for d in devices if len(d.get("key", "")) == 16]
   code = qrcode.QRCode(error_correction=qrcode.constants.ERROR_CORRECT_L, border=2)
   code.add_data(json.dumps({"type": "lampcontrol", "version": 1, "lamps": lamps}, separators=(",", ":")))
   code.print_ascii(invert=True)
   ```

4. The **user** runs `.venv/bin/python -m tinytuya wizard` in their own terminal window. It asks for the API
   Key and API Secret (**Access ID** and **Access Secret** on the project's **Overview** page), a device ID (any lamp's, or `scan`) and the region
   (`eu` for Central Europe, `us` for Western America). Answer **n** when it offers to poll the local devices.
5. The **user** runs `.venv/bin/python show_code.py` in the same window. In Lamp Control they tap **+** and scan the
   code. It holds the keys, so nobody else should see it. If it doesn't fit, make the window larger or the text
   smaller. All devices in the account are included; the user can remove others in the app.
6. The user closes the terminal window. With their permission, delete the folder: it contains the keys.

A name like `Bedroom | Lamp Left` puts the lamp "Lamp Left" in the room "Bedroom".

## If the app doesn't reach a lamp

- The phone and the lamp must be in the same Wi-Fi, without a guest network or client isolation between them.
- iOS must allow the app to use the local network (**Settings › Apps › Lamp Control**).
- The app only speaks Tuya's local protocol 3.5. `.venv/bin/python -m tinytuya scan` shows each device's version
  without its key, unless `devices.json` is in the folder.
- Pairing a lamp again in Smart Life changes its key. Fetch it again then.
- Tuya error 28841002, or an expired service: the free IoT Core trial has to be extended in the project's
  **Service API** tab. This only affects fetching keys, not the app.
