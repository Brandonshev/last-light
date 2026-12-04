"""Packs the rendered PNGs into icon.ico (Windows) and icon.icns (macOS).

Run after tools/make_icon.gd:   python tools/pack_icons.py
Both formats just wrap PNG data, so no imaging library is needed.
"""
import os
import struct

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "branding")


def png(name):
    with open(os.path.join(OUT, name), "rb") as f:
        data = f.read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", name
    return data


def make_ico():
    sizes = [16, 24, 32, 48, 64, 128, 256]
    blobs = [png("icon_%d.png" % s) for s in sizes]
    head = struct.pack("<HHH", 0, 1, len(sizes))
    offset = 6 + 16 * len(sizes)
    entries = b""
    for s, b in zip(sizes, blobs):
        dim = 0 if s >= 256 else s
        entries += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(b), offset)
        offset += len(b)
    with open(os.path.join(OUT, "icon.ico"), "wb") as f:
        f.write(head + entries + b"".join(blobs))


def make_icns():
    # (type, pixel size) - every PNG-backed slot macOS looks for, 1x and @2x.
    slots = [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256),
             ("ic09", 512), ("ic10", 1024), ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512)]
    body = b""
    for kind, s in slots:
        b = png("mac_%d.png" % s)
        body += kind.encode("ascii") + struct.pack(">I", len(b) + 8) + b
    with open(os.path.join(OUT, "icon.icns"), "wb") as f:
        f.write(b"icns" + struct.pack(">I", len(body) + 8) + body)


if __name__ == "__main__":
    make_ico()
    make_icns()
    for n in ("icon.ico", "icon.icns"):
        print(n, os.path.getsize(os.path.join(OUT, n)), "bytes")
