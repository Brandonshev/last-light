#!/usr/bin/env python3
"""Smoke test for relay.py. Usage: python test_relay.py [ws_host] [port]"""
import base64
import json
import os
import socket
import struct
import sys
import urllib.request

HOST = sys.argv[1] if len(sys.argv) > 1 else "127.0.0.1"
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8790


class WS:
    def __init__(self):
        self.s = socket.create_connection((HOST, PORT), timeout=5)
        key = base64.b64encode(os.urandom(16)).decode()
        self.s.sendall(("GET / HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                        "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % key).encode())
        resp = b""
        while b"\r\n\r\n" not in resp:
            resp += self.s.recv(1)
        assert b" 101 " in resp, resp

    def send(self, obj):
        p = json.dumps(obj).encode()
        mask = os.urandom(4)
        n = len(p)
        hdr = struct.pack("!BB", 0x81, 0x80 | n) if n < 126 else struct.pack("!BBH", 0x81, 0x80 | 126, n)
        self.s.sendall(hdr + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(p)))

    def _read(self, n):
        b = b""
        while len(b) < n:
            chunk = self.s.recv(n - len(b))
            if not chunk:
                raise EOFError
            b += chunk
        return b

    def recv(self):
        while True:
            h = self._read(2)
            n = h[1] & 0x7F
            if n == 126:
                n = struct.unpack("!H", self._read(2))[0]
            data = self._read(n)
            if h[0] & 0x0F == 0x1:
                return json.loads(data)

    def close(self):
        self.s.close()


def check(cond, label):
    print(("PASS " if cond else "FAIL ") + label)
    if not cond:
        sys.exit(1)


health = json.loads(urllib.request.urlopen("http://%s:%d/health" % (HOST, PORT), timeout=5).read())
check(health.get("ok") is True, "health check")

a = WS(); a.send({"t": "create", "name": "Alpha"}); r = a.recv()
check(r["t"] == "created" and len(r["code"]) == 4, "create room -> %s" % r.get("code"))
code = r["code"]

b = WS(); b.send({"t": "join", "code": "ZZZZ" if code != "ZZZZ" else "YYYY", "name": "B"})
check(b.recv() == {"t": "error", "code": "no_room"}, "wrong code rejected")
b.send({"t": "join", "code": code.lower(), "name": "Beta"}); r = b.recv()
check(r["t"] == "joined" and r["host"] == 1 and r["peers"][0]["name"] == "Alpha", "join by code")
check(a.recv() == {"t": "peer_joined", "id": r["id"], "name": "Beta"}, "host told of join")

c = WS(); c.send({"t": "join", "code": code, "name": "Gamma"})
check(c.recv() == {"t": "error", "code": "full"}, "third player gets room full")
c.close()

b.send({"t": "msg", "to": "host", "d": {"k": "input", "v": [1, 0]}})
check(a.recv() == {"t": "msg", "from": 2, "d": {"k": "input", "v": [1, 0]}}, "client -> host relay")
a.send({"t": "msg", "to": "all", "d": {"k": "state"}})
check(b.recv()["d"] == {"k": "state"}, "host -> all relay")

b.close()
check(a.recv() == {"t": "peer_left", "id": 2}, "disconnect notified")

d = WS(); d.send({"t": "join", "code": code, "name": "Delta"}); d.recv(); a.recv()
a.close()
check(d.recv() == {"t": "host_left"}, "host leaving closes room")
d.close()
print("ALL PASS")
