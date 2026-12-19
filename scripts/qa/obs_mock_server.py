#!/usr/bin/env python3
"""Tiny one-shot obs-websocket v5 mock used by the OBS handshake test.

Binds 127.0.0.1:0, writes the chosen port to argv[1], performs one Hello /
Identify / Identified handshake and answers GetVersion, GetRecordStatus and
GetStreamStatus. argv[2] optionally supplies a password for authentication.
No third-party packages and no network beyond loopback.
"""
from __future__ import annotations

import base64
import hashlib
import json
import socket
import struct
import sys
from pathlib import Path

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
# Values from obs-websocket's protocol documentation.
CHALLENGE = "+IxH4CnCiqpX1rM9scsNynZzbOe4KhDeYcTNS3PDaeY="
SALT = "lM1GncleQOaCu9lT1yeUZhFYnqhsLLP1G5lAGo3ixaI="


def read_exact(conn: socket.socket, count: int) -> bytes:
    data = b""
    while len(data) < count:
        chunk = conn.recv(count - len(data))
        if not chunk:
            raise EOFError("connection closed")
        data += chunk
    return data


def read_frame(conn: socket.socket) -> tuple[int, bytes]:
    first, second = read_exact(conn, 2)
    opcode = first & 0x0F
    masked = second & 0x80
    length = second & 0x7F
    if length == 126:
        length = struct.unpack(">H", read_exact(conn, 2))[0]
    elif length == 127:
        length = struct.unpack(">Q", read_exact(conn, 8))[0]
    mask = read_exact(conn, 4) if masked else b"\x00\x00\x00\x00"
    payload = bytearray(read_exact(conn, length))
    if masked:
        for i in range(length):
            payload[i] ^= mask[i % 4]
    return opcode, bytes(payload)


def make_frame(payload: bytes, opcode: int = 1) -> bytes:
    header = bytearray([0x80 | opcode])
    length = len(payload)
    if length < 126:
        header.append(length)
    elif length <= 0xFFFF:
        header.append(126)
        header.extend(struct.pack(">H", length))
    else:
        header.append(127)
        header.extend(struct.pack(">Q", length))
    return bytes(header) + payload


def send_json(conn: socket.socket, value: dict) -> None:
    conn.sendall(make_frame(json.dumps(value, separators=(",", ":")).encode("utf-8")))


def expected_auth(password: str) -> str:
    secret = base64.b64encode(hashlib.sha256((password + SALT).encode("utf-8")).digest()).decode("ascii")
    return base64.b64encode(hashlib.sha256((secret + CHALLENGE).encode("utf-8")).digest()).decode("ascii")


def serve(conn: socket.socket, password: str) -> None:
    conn.settimeout(12)
    request = b""
    while b"\r\n\r\n" not in request:
        chunk = conn.recv(4096)
        if not chunk:
            return
        request += chunk
    headers = request.split(b"\r\n\r\n", 1)[0].decode("latin1").split("\r\n")
    key = ""
    for line in headers[1:]:
        if line.lower().startswith("sec-websocket-key:"):
            key = line.split(":", 1)[1].strip()
    if not key:
        raise ValueError("missing Sec-WebSocket-Key")
    accept = base64.b64encode(hashlib.sha1((key + GUID).encode("ascii")).digest()).decode("ascii")
    conn.sendall(
        (
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Accept: {accept}\r\n\r\n"
        ).encode("ascii")
    )

    hello = {
        "op": 0,
        "d": {
            "obsStudioVersion": "31.0.0",
            "obsWebSocketVersion": "5.5.0",
            "rpcVersion": 1,
        },
    }
    if password:
        hello["d"]["authentication"] = {"challenge": CHALLENGE, "salt": SALT}
    send_json(conn, hello)

    opcode, payload = read_frame(conn)
    if opcode != 1:
        raise ValueError("expected Identify text frame")
    identify = json.loads(payload)
    if identify.get("op") != 1 or int(identify.get("d", {}).get("rpcVersion", 0)) != 1:
        raise ValueError(f"unexpected Identify: {identify!r}")
    if password and identify.get("d", {}).get("authentication") != expected_auth(password):
        raise ValueError("authentication mismatch")
    send_json(conn, {"op": 2, "d": {"negotiatedRpcVersion": 1}})

    data_by_type = {
        "GetVersion": {
            "obsVersion": "31.0.0",
            "obsWebSocketVersion": "5.5.0",
            "rpcVersion": 1,
            "availableRequests": [],
            "supportedImageFormats": [],
            "platform": "macos",
            "platformDescription": "macOS test mock",
        },
        "GetRecordStatus": {
            "outputActive": True,
            "outputPaused": False,
            "outputTimecode": "00:00:12.000",
            "outputDuration": 12000,
            "outputBytes": 123456,
        },
        "GetStreamStatus": {
            "outputActive": False,
            "outputReconnecting": False,
            "outputTimecode": "00:00:00.000",
            "outputDuration": 0,
            "outputCongestion": 0,
            "outputBytes": 0,
            "outputSkippedFrames": 0,
            "outputTotalFrames": 0,
        },
    }
    answered: set[str] = set()
    while len(answered) < 3:
        opcode, payload = read_frame(conn)
        if opcode == 8:
            break
        if opcode != 1:
            continue
        request_msg = json.loads(payload)
        if request_msg.get("op") != 6:
            continue
        data = request_msg.get("d", {})
        request_type = data.get("requestType")
        request_id = data.get("requestId", "")
        if request_type not in data_by_type:
            send_json(conn, {
                "op": 7,
                "d": {
                    "requestType": request_type,
                    "requestId": request_id,
                    "requestStatus": {"result": False, "code": 204, "comment": "unknown mock request"},
                },
            })
            continue
        answered.add(request_type)
        send_json(conn, {
            "op": 7,
            "d": {
                "requestType": request_type,
                "requestId": request_id,
                "requestStatus": {"result": True, "code": 100},
                "responseData": data_by_type[request_type],
            },
        })


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: obs_mock_server.py PORT_FILE [PASSWORD]", file=sys.stderr)
        return 2
    port_file = Path(sys.argv[1])
    password = sys.argv[2] if len(sys.argv) > 2 else ""
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(("127.0.0.1", 0))
    server.listen(1)
    port_file.write_text(str(server.getsockname()[1]), encoding="utf-8")
    try:
        conn, _ = server.accept()
        with conn:
            serve(conn, password)
        return 0
    finally:
        server.close()


if __name__ == "__main__":
    raise SystemExit(main())
