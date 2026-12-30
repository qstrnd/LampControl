import json
from lamp import connect, load

info = load()
print("name:", info.get("name"), "| key present:", bool(info.get("key")), "| key length:", len(info.get("key", "")))
print("mapping:", json.dumps(info.get("mapping"), indent=1, ensure_ascii=False))
d = connect()
print("status:", json.dumps(d.status(), ensure_ascii=False))
d.close()
