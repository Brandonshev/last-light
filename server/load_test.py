#!/usr/bin/env python3
"""Two-client soak test for relay.py, shaped like a real session.

Usage: python load_test.py [host] [port] [seconds]
The guest sends inputs at 20 Hz; the host sends ~600-byte state snapshots
at 20 Hz to everyone. The guest echoes a ping every second so we can time
the round trip guest -> relay -> host -> relay -> guest.
"""
import json
import socket
import statistics
import sys
import threading
import time

sys.argv += [None] * 4
HOST = sys.argv[1] or "127.0.0.1"
PORT = int(sys.argv[2] or 8790)
SECS = float(sys.argv[3] or 60)

sys.argv = [sys.argv[0], HOST, str(PORT)]
exec(open(__file__.replace("load_test.py", "test_relay.py"), encoding="utf-8").read().split("health = json.loads")[0])

stats = {"host_rx": 0, "guest_rx": 0, "errors": 0}
rtts = []
stop = time.time() + SECS

host = WS(); host.send({"t": "create", "name": "LoadHost"}); code = host.recv()["code"]
guest = WS(); guest.send({"t": "join", "code": code, "name": "LoadGuest"}); guest.recv(); host.recv()
for w in (host, guest):
    w.s.settimeout(2)
print("room", code, "- running %ds" % SECS)
lock = threading.Lock()


def host_loop():
    snap = {"k": "state", "pos": [[1.234, 0.0, 5.678]] * 2, "nodes": list(range(120)), "tide": 0.5, "o2": 77.7}
    nxt = time.time()
    while time.time() < stop:
        if time.time() >= nxt:
            host.send({"t": "msg", "to": "all", "d": snap})
            nxt += 0.05
        try:
            host.s.settimeout(max(0.001, nxt - time.time()))
            m = host.recv()
        except (socket.timeout, TimeoutError):
            continue
        with lock:
            stats["host_rx"] += 1
        d = m.get("d", {})
        if m.get("t") == "error":
            stats["errors"] += 1
        elif d.get("k") == "ping":
            host.send({"t": "msg", "to": 2, "d": {"k": "pong", "t0": d["t0"]}})


def guest_rx():
    while time.time() < stop + 1:
        try:
            m = guest.recv()
        except (socket.timeout, TimeoutError, OSError, EOFError):
            if time.time() > stop:
                return
            continue
        with lock:
            stats["guest_rx"] += 1
        if m.get("t") == "error":
            stats["errors"] += 1
        elif m.get("d", {}).get("k") == "pong":
            rtts.append((time.time() - m["d"]["t0"]) * 1000)


threads = [threading.Thread(target=host_loop), threading.Thread(target=guest_rx)]
for t in threads:
    t.start()
sent = 0
last_ping = 0.0
while time.time() < stop:
    guest.send({"t": "msg", "to": "host", "d": {"k": "input", "v": [1, 0], "e": False}})
    sent += 1
    if time.time() - last_ping >= 1.0:
        last_ping = time.time()
        guest.send({"t": "msg", "to": "host", "d": {"k": "ping", "t0": last_ping}})
        sent += 1
    time.sleep(0.05)
for t in threads:
    t.join()
host.close(); guest.close()
exp_guest = int(SECS * 20)
print("guest sent %d, host received %d" % (sent, stats["host_rx"]))
print("host sent ~%d snapshots, guest received %d (incl. pongs)" % (exp_guest, stats["guest_rx"]))
print("relay errors: %d" % stats["errors"])
if rtts:
    rtts.sort()
    print("round trip ms: min %.0f  median %.0f  p95 %.0f  max %.0f  (%d pings)" % (
        rtts[0], statistics.median(rtts), rtts[int(len(rtts) * 0.95) - 1], rtts[-1], len(rtts)))
