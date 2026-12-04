#!/usr/bin/env python3
"""Last Light relay: a tiny dependency-free WebSocket room relay.

Python 3.8+ standard library only.

Protocol (JSON text frames):
  client -> relay
    {"t":"create","name":str}                -> becomes host of a new room
    {"t":"join","code":str,"name":str}       -> joins an existing room
    {"t":"msg","to":"host"|"all"|int,"d":any} -> relayed to room members
  relay -> client
    {"t":"created","code","id","host"}
    {"t":"joined","code","id","host","peers":[{"id","name"}]}
    {"t":"peer_joined","id","name"}  {"t":"peer_left","id"}  {"t":"host_left"}
    {"t":"msg","from":int,"d":any}
    {"t":"error","code":"no_room"|"full"|"bad_request"|"rate_limited"|"already_in_room"}

HTTP GET /health returns {"ok":true,"rooms":n,"clients":n}.

Env vars: RELAY_HOST (0.0.0.0), RELAY_PORT (8790), RELAY_MAX_PLAYERS (2).
"""
import asyncio
import base64
import hashlib
import json
import logging
import os
import random
import struct
import time

HOST = os.environ.get("RELAY_HOST", "0.0.0.0")
PORT = int(os.environ.get("RELAY_PORT", "8790"))
MAX_PLAYERS = max(2, min(4, int(os.environ.get("RELAY_MAX_PLAYERS", "2"))))

MAX_FRAME = 64 * 1024           # largest accepted message
MAX_CONN_PER_IP = 12
CREATE_PER_MIN_PER_IP = 20
MSG_RATE = 60.0                  # sustained messages/sec per client
MSG_BURST = 120.0
IDLE_TIMEOUT = 75                # seconds without any frame -> drop
PING_EVERY = 20
CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ"  # no I / O (look like 1 / 0)
WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

log = logging.getLogger("relay")
rooms = {}                       # code -> Room
conns_per_ip = {}                # ip -> count
creates_per_ip = {}              # ip -> [timestamps]


class Room:
    def __init__(self, code):
        self.code = code
        self.clients = {}        # id -> Client
        self.host_id = 1
        self.next_id = 1


class Client:
    def __init__(self, reader, writer, ip):
        self.reader = reader
        self.writer = writer
        self.ip = ip
        self.room = None
        self.id = 0
        self.name = ""
        self.tokens = MSG_BURST
        self.last_refill = time.monotonic()
        self.last_seen = time.monotonic()
        self.dropped = 0
        self.closed = False

    def allow(self):
        now = time.monotonic()
        self.tokens = min(MSG_BURST, self.tokens + (now - self.last_refill) * MSG_RATE)
        self.last_refill = now
        if self.tokens >= 1:
            self.tokens -= 1
            return True
        self.dropped += 1
        return False


# ---------------------------------------------------------------- framing
async def send_frame(c, opcode, payload=b""):
    if c.closed:
        return
    n = len(payload)
    if n < 126:
        header = struct.pack("!BB", 0x80 | opcode, n)
    elif n < 65536:
        header = struct.pack("!BBH", 0x80 | opcode, 126, n)
    else:
        header = struct.pack("!BBQ", 0x80 | opcode, 127, n)
    try:
        c.writer.write(header + payload)
        await c.writer.drain()
    except (ConnectionError, OSError):
        c.closed = True


async def send_json(c, obj):
    await send_frame(c, 0x1, json.dumps(obj, separators=(",", ":")).encode())


async def read_frame(c):
    """Returns (opcode, payload) for a complete message, or None on close/error."""
    buf = b""
    msg_op = None
    while True:
        h = await c.reader.readexactly(2)
        fin, op = h[0] & 0x80, h[0] & 0x0F
        masked, n = h[1] & 0x80, h[1] & 0x7F
        if not masked:
            return None
        if n == 126:
            n = struct.unpack("!H", await c.reader.readexactly(2))[0]
        elif n == 127:
            n = struct.unpack("!Q", await c.reader.readexactly(8))[0]
        if n > MAX_FRAME or len(buf) + n > MAX_FRAME:
            return None
        mask = await c.reader.readexactly(4)
        data = bytearray(await c.reader.readexactly(n))
        for i in range(n):
            data[i] ^= mask[i & 3]
        c.last_seen = time.monotonic()
        if op >= 0x8:                       # control frames
            if op == 0x8:
                return None
            if op == 0x9:
                await send_frame(c, 0xA, bytes(data))
            continue
        if op != 0x0:
            msg_op = op
        buf += data
        if fin:
            return msg_op, bytes(buf)


async def handshake(c):
    raw = await asyncio.wait_for(c.reader.readuntil(b"\r\n\r\n"), timeout=10)
    if len(raw) > 8192:
        return False
    lines = raw.decode("latin-1").split("\r\n")
    parts = lines[0].split(" ")
    path = parts[1] if len(parts) > 1 else "/"
    headers = {}
    for line in lines[1:]:
        if ":" in line:
            k, v = line.split(":", 1)
            headers[k.strip().lower()] = v.strip()
    if headers.get("upgrade", "").lower() != "websocket":
        if path.startswith("/health"):
            body = json.dumps({"ok": True, "rooms": len(rooms),
                               "clients": sum(len(r.clients) for r in rooms.values())}).encode()
            c.writer.write(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"
                           b"Access-Control-Allow-Origin: *\r\nConnection: close\r\n"
                           b"Content-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
        else:
            c.writer.write(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        await c.writer.drain()
        return False
    key = headers.get("sec-websocket-key", "")
    accept = base64.b64encode(hashlib.sha1((key + WS_GUID).encode()).digest()).decode()
    c.writer.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n"
                    "Connection: Upgrade\r\nSec-WebSocket-Accept: " + accept + "\r\n\r\n").encode())
    await c.writer.drain()
    return True


# ---------------------------------------------------------------- rooms
def new_code():
    for _ in range(1000):
        code = "".join(random.choice(CODE_ALPHABET) for _ in range(4))
        if code not in rooms:
            return code
    raise RuntimeError("no free room codes")


def clean_name(v, fallback):
    s = str(v or "").strip()[:16]
    return s or fallback


async def leave_room(c):
    room = c.room
    if room is None:
        return
    c.room = None
    room.clients.pop(c.id, None)
    if c.id == room.host_id:
        # Host-authoritative: the room ends with its host.
        for other in list(room.clients.values()):
            await send_json(other, {"t": "host_left"})
            other.room = None
        room.clients.clear()
    else:
        for other in room.clients.values():
            await send_json(other, {"t": "peer_left", "id": c.id})
    if not room.clients:
        rooms.pop(room.code, None)
        log.info("room %s closed", room.code)


async def handle_message(c, text):
    try:
        m = json.loads(text)
        t = m["t"]
    except (ValueError, KeyError, TypeError):
        await send_json(c, {"t": "error", "code": "bad_request"})
        return

    if t == "create":
        if c.room:
            return await send_json(c, {"t": "error", "code": "already_in_room"})
        now = time.time()
        stamps = [s for s in creates_per_ip.get(c.ip, []) if now - s < 60]
        if len(stamps) >= CREATE_PER_MIN_PER_IP:
            return await send_json(c, {"t": "error", "code": "rate_limited"})
        stamps.append(now)
        creates_per_ip[c.ip] = stamps
        room = Room(new_code())
        rooms[room.code] = room
        c.room, c.id, c.name = room, room.next_id, clean_name(m.get("name"), "Player 1")
        room.next_id += 1
        room.host_id = c.id
        room.clients[c.id] = c
        log.info("room %s created", room.code)
        await send_json(c, {"t": "created", "code": room.code, "id": c.id, "host": c.id,
                            "max": MAX_PLAYERS})

    elif t == "join":
        if c.room:
            return await send_json(c, {"t": "error", "code": "already_in_room"})
        code = str(m.get("code", "")).strip().upper()
        room = rooms.get(code)
        if room is None:
            return await send_json(c, {"t": "error", "code": "no_room"})
        if len(room.clients) >= MAX_PLAYERS:
            return await send_json(c, {"t": "error", "code": "full"})
        c.room, c.id = room, room.next_id
        c.name = clean_name(m.get("name"), "Player %d" % (len(room.clients) + 1))
        room.next_id += 1
        peers = [{"id": o.id, "name": o.name} for o in room.clients.values()]
        room.clients[c.id] = c
        await send_json(c, {"t": "joined", "code": room.code, "id": c.id,
                            "host": room.host_id, "peers": peers, "name": c.name})
        for o in room.clients.values():
            if o is not c:
                await send_json(o, {"t": "peer_joined", "id": c.id, "name": c.name})

    elif t == "msg":
        room = c.room
        if room is None:
            return
        if not c.allow():
            if c.dropped > 500:
                c.closed = True
            return
        out = json.dumps({"t": "msg", "from": c.id, "d": m.get("d")},
                         separators=(",", ":")).encode()
        to = m.get("to", "all")
        if to == "host":
            targets = [room.clients.get(room.host_id)]
        elif to == "all":
            targets = [o for o in room.clients.values() if o is not c]
        else:
            try:
                targets = [room.clients.get(int(to))]
            except (TypeError, ValueError):
                targets = []
        for o in targets:
            if o is not None and o is not c:
                await send_frame(o, 0x1, out)

    elif t == "ping":
        await send_json(c, {"t": "pong"})


async def pinger(c):
    while not c.closed:
        await asyncio.sleep(PING_EVERY)
        if time.monotonic() - c.last_seen > IDLE_TIMEOUT:
            c.closed = True
            try:
                c.writer.close()
            except Exception:
                pass
            return
        await send_frame(c, 0x9, b"hb")


async def handle_conn(reader, writer):
    peer = writer.get_extra_info("peername") or ("?", 0)
    ip = peer[0]
    if conns_per_ip.get(ip, 0) >= MAX_CONN_PER_IP:
        writer.close()
        return
    conns_per_ip[ip] = conns_per_ip.get(ip, 0) + 1
    c = Client(reader, writer, ip)
    ping_task = None
    try:
        if not await handshake(c):
            return
        ping_task = asyncio.ensure_future(pinger(c))
        while not c.closed:
            frame = await read_frame(c)
            if frame is None:
                break
            op, payload = frame
            if op == 0x1:
                await handle_message(c, payload.decode("utf-8", "replace"))
    except (asyncio.IncompleteReadError, asyncio.TimeoutError, asyncio.LimitOverrunError,
            ConnectionError, OSError):
        pass
    except Exception:
        log.exception("unexpected error")
    finally:
        if ping_task:
            ping_task.cancel()
        await leave_room(c)
        c.closed = True
        conns_per_ip[ip] = conns_per_ip.get(ip, 1) - 1
        if conns_per_ip[ip] <= 0:
            conns_per_ip.pop(ip, None)
        try:
            writer.close()
        except Exception:
            pass


async def main():
    server = await asyncio.start_server(handle_conn, HOST, PORT, limit=16384)
    log.info("relay listening on %s:%d (max %d players/room)", HOST, PORT, MAX_PLAYERS)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
