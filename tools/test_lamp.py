"""Exercise power, brightness, color and white on the real lamp, then restore it."""
import json
import time

from lamp import connect

PAUSE = 2.5


def hsv(h, s, v):
    return f"{h:04x}{s:04x}{v:04x}"


def read():
    d = connect()  # fresh connection: the reply is the lamp's own state, not a queued push
    try:
        r = d.status()
    finally:
        d.close()
    if "dps" not in (r or {}):
        raise RuntimeError(f"status failed: {r}")
    return r["dps"]


def write(values):
    d = connect()
    try:
        return d.set_multiple_values(values)
    finally:
        d.close()


results = []


def step(name, values):
    t = time.monotonic()
    reply = write(values)
    ms = (time.monotonic() - t) * 1000
    time.sleep(0.6)
    got = read()
    ok = all(got.get(k) == v for k, v in values.items())
    results.append(ok)
    print(f"{'PASS' if ok else 'FAIL'}  {name:<26} sent={json.dumps(values)} read={json.dumps(got)} "
          f"reply={json.dumps(reply)} {ms:.0f}ms", flush=True)
    time.sleep(PAUSE)


original = read()
print("original:", json.dumps(original), flush=True)
try:
    step("power off", {"20": False})
    step("power on", {"20": True})
    step("red, V 100%", {"21": "colour", "24": hsv(0, 1000, 1000)})
    step("red, V 10%", {"24": hsv(0, 1000, 100)})
    step("red, V 1%", {"24": hsv(0, 1000, 10)})
    step("green", {"24": hsv(120, 1000, 1000)})
    step("blue", {"24": hsv(240, 1000, 1000)})
    step("S 0 in color mode", {"24": hsv(0, 0, 1000)})
    step("white mode", {"21": "white"})
finally:
    restore = {k: original[k] for k in ("21", "24") if k in original}
    write(restore)
    time.sleep(0.5)
    write({"20": original["20"]})
    time.sleep(0.8)
    final = read()
    same = all(final.get(k) == original.get(k) for k in ("20", "21", "24"))
    print("restored:", same, json.dumps(final))
print(f"{sum(results)}/{len(results)} steps confirmed by readback")
