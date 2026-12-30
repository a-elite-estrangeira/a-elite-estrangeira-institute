import base64
import json
import os
import re
import socket
import struct
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
READING = ROOT / "hooks" / "state" / "usage-reading.json"
LOG = ROOT / "hooks" / "logs" / "usage-reading.jsonl"


def discover_chat_target():
    for port in range(9222, 9232):
        try:
            targets = json.load(urllib.request.urlopen(f"http://127.0.0.1:{port}/json/list", timeout=2))
        except Exception:
            continue
        for target in targets:
            if target.get("webSocketDebuggerUrl") and "Chat" in (target.get("title") or ""):
                return target["webSocketDebuggerUrl"]
    return None


def read_dom_text(ws_url):
    hostport = ws_url.split("/")[2]
    path = "/" + "/".join(ws_url.split("/")[3:])
    host, port = hostport.split(":")
    sock = socket.create_connection((host, int(port)), timeout=5)
    key = base64.b64encode(os.urandom(16)).decode()
    sock.sendall(
        f"GET {path} HTTP/1.1\r\nHost: {hostport}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n".encode()
    )
    buf = b""
    while b"\r\n\r\n" not in buf:
        buf += sock.recv(4096)
    msg = json.dumps(
        {"id": 1, "method": "Runtime.evaluate", "params": {"expression": "document.body.innerText", "returnByValue": True}}
    ).encode()
    mask = os.urandom(4)
    masked = bytes(b ^ mask[i % 4] for i, b in enumerate(msg))
    header = bytearray([0x81])
    if len(msg) < 126:
        header.append(0x80 | len(msg))
    elif len(msg) < 65536:
        header.append(0x80 | 126)
        header += struct.pack(">H", len(msg))
    else:
        header.append(0x80 | 127)
        header += struct.pack(">Q", len(msg))
    sock.sendall(bytes(header) + mask + masked)
    data = b""
    sock.settimeout(3)
    try:
        while True:
            chunk = sock.recv(65536)
            if not chunk:
                break
            data += chunk
    except Exception:
        pass
    sock.close()
    return data.decode(errors="ignore")


def publish(latest):
    READING.parent.mkdir(parents=True, exist_ok=True)
    LOG.parent.mkdir(parents=True, exist_ok=True)
    READING.write_text(json.dumps({"latest": latest, "at": time.strftime("%Y-%m-%dT%H:%M:%S")}))
    with LOG.open("a", encoding="utf-8") as log:
        log.write(json.dumps({"latest": latest, "at": time.strftime("%Y-%m-%dT%H:%M:%S")}) + "\n")


def main():
    seen = []
    if READING.exists():
        try:
            seen.append(json.loads(READING.read_text()).get("latest"))
        except Exception:
            pass
    while True:
        ws_url = discover_chat_target()
        if ws_url:
            try:
                values = re.findall(r"[0-9.]+k in / [0-9]+ out", read_dom_text(ws_url))
                for value in values:
                    if value not in seen:
                        seen.append(value)
                        publish(value)
            except Exception:
                pass
        time.sleep(2)


if __name__ == "__main__":
    main()
