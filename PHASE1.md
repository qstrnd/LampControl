# Phase 1: lamp verification

Tested 2026-12-30 with TinyTuya 1.22.1 on "Living Room | RGB Floor Lamp TV Left".

## Connection
- Tuya LAN protocol **3.5**, TCP port 6668, product ID `c1fnkgcv0jlrysck`
- Test lamp: IP `192.168.1.80` (may change unless reserved in the router), device ID `bf00000000000000000000`
- The local key is only in `devices.json` (git-ignored). Re-pairing the lamp changes it.

## Data points
| DP | Tuya code | Type | Meaning | Checked on the lamp |
|---|---|---|---|---|
| 20 | `switch_led` | bool | Power | written and read back |
| 21 | `work_mode` | enum | `white`, `colour`, `scene`, `music` | `white` and `colour` written and read back |
| 24 | `colour_data` | 12 hex chars | HSV, see below | written and read back |
| 26 | `countdown` | int, 0-86400 s | Off timer | read only |
| 27 | `music_data` | JSON per the cloud | Music sync | not tested, not in status |
| 28 | `control_data` | JSON per the cloud | Live adjustment | not tested, not in status |

**DP 22 (brightness) and DP 23 (color temperature) are neither in the cloud map nor reported by the lamp**,
also not in `white` mode.

### DP 24 format
Three big-endian 16-bit values in lowercase hex: `HHHHSSSSVVVV`.
H is 0-360, S is 0-1000, V is 0-1000. Full red is `000003e803e8`.

Brightness is V: keep H and S and change V. V = 10 (1%) was accepted; lower values were not tested.

### Changes while the lamp is off
A new color is ignored while the lamp is off. DP 20 `true`, DP 21 and DP 24 in one command work: the lamp
turns on in the new color.

## Limits of these tests
"Read back" means the lamp reported the new value. How it looked was not measured.
