"""Writes the test vectors for the TuyaLAN package, using TinyTuya as the reference.

The key, nonces and device ID are made up; no real device data is read. Output is deterministic.
Run from anywhere: .venv/bin/python tools/generate_vectors.py
"""
import hmac
import json
import pathlib
from hashlib import sha256
from unittest import mock

import tinytuya
from tinytuya.core import command_types as CT
from tinytuya.core import header as H
from tinytuya.core.message_helper import TuyaMessage, pack_message, unpack_message

OUT = pathlib.Path(__file__).resolve().parent.parent / "TuyaLAN/Tests/TuyaLANTests/Resources/vectors.json"
KEY = "0123456789abcdeF"
IV = b"abcdefghijkl"
TIME = 1700000000
LOCAL_NONCE = bytes(range(16))
REMOTE_NONCE = bytes(range(100, 116))

device = tinytuya.Device("bf00000000000000000000", "127.0.0.1", KEY, version=3.5)


def pack(seq, cmd, payload, retcode=None):
    msg = TuyaMessage(seq, cmd, retcode, payload, 0, True, H.PREFIX_6699_VALUE, IV)
    return pack_message(msg, hmac_key=KEY.encode())


def request(name, command, dps=None):
    """A message from us, built by TinyTuya's payload generator and encoder."""
    with mock.patch("time.time", return_value=TIME), mock.patch("os.urandom", return_value=IV):
        payload = device.generate_payload(command, dps)
        device.seqno = 70000
        frame = device._encode_message(payload)
    sent = unpack_message(frame, hmac_key=KEY.encode(), no_retcode=True)
    assert sent.crc_good
    return {"name": name, "dps": dps, "sequence": sent.seqno, "command": sent.cmd,
            "payload": sent.payload.hex(), "frame": frame.hex()}


def reply(name, command, body, retcode=0):
    """A message from the lamp. The expected result is what TinyTuya decodes from it."""
    frame = pack(9, command, body, retcode)
    got = unpack_message(frame, hmac_key=KEY.encode())
    assert got.crc_good
    dps = device._decode_payload(got.payload).get("dps") if body.endswith(b"}") else None
    return {"name": name, "command": got.cmd, "returnCode": got.retcode, "dps": dps, "frame": frame.hex()}


requests = [
    request("query", CT.DP_QUERY),
    request("power on", CT.CONTROL, {"20": True}),
    request("power off", CT.CONTROL, {"20": False}),
    request("color", CT.CONTROL, {"21": "colour", "24": "000003e803e8"}),
    request("integer", CT.CONTROL, {"26": 3600}),
]
replies = [
    reply("status", CT.DP_QUERY_NEW, b'{"dps":{"20":true,"21":"colour","24":"00060347012c","26":0}}'),
    reply("push", CT.STATUS, H.PROTOCOL_35_HEADER + b'{"protocol":4,"t":1700000000,"data":{"dps":{"20":false}}}'),
    reply("ack", CT.CONTROL_NEW, b""),
    reply("rejected", CT.CONTROL_NEW, b"data unvalid", retcode=1),
]

with mock.patch("os.urandom", return_value=LOCAL_NONCE):
    start = device._negotiate_session_key_generate_step_1()
response = REMOTE_NONCE + hmac.new(KEY.encode(), LOCAL_NONCE, sha256).digest()
finish = device._negotiate_session_key_generate_step_3(
    TuyaMessage(1, CT.SESS_KEY_NEG_RESP, 0, response, 0, True, H.PREFIX_6699_VALUE, None))
assert finish, "TinyTuya rejected the handshake response"
device._negotiate_session_key_generate_finalize()

vectors = {
    "tinytuyaVersion": tinytuya.version,
    "key": KEY,
    "iv": IV.hex(),
    "timestamp": TIME,
    "requests": requests,
    "replies": replies,
    "handshake": {
        "startCommand": start.cmd, "localNonce": start.payload.hex(),
        "responseCommand": CT.SESS_KEY_NEG_RESP, "response": response.hex(),
        "responseFrame": pack(1, CT.SESS_KEY_NEG_RESP, response, 0).hex(),
        "finishCommand": finish.cmd, "confirmation": finish.payload.hex(),
        "sessionKey": device.local_key.hex(),
    },
}
OUT.write_text(json.dumps(vectors, indent=2) + "\n")
print(f"{len(requests)} requests, {len(replies)} replies -> {OUT.name}")
