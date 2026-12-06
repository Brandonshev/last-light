"""Builds export/Game A.zip: macOS .app (Unix modes kept), Windows .exe, README.txt.
Run after exporting both presets:  python tools/make_submission.py . "export/Game A.zip"
Test build (debug export into export/test/):  python tools/make_submission.py . "export/test/Last Light TEST build.zip" export/test
"""
import zipfile, sys, os
root = sys.argv[1]; out = sys.argv[2]
builds = sys.argv[3] if len(sys.argv) > 3 else "export"   # folder holding macos/ and windows/
mac = zipfile.ZipFile(os.path.join(root, builds, "macos/LastLight.zip"))
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    dirs = set()
    for info in mac.infolist():
        parts = info.filename.split("/")[:-1]
        for i in range(1, len(parts) + 1):
            d = "/".join(parts[:i]) + "/"
            if d not in dirs:
                dirs.add(d)
                zi = zipfile.ZipInfo(d, date_time=info.date_time)
                zi.create_system = 3
                zi.external_attr = (0o40755 << 16) | 0x10
                z.writestr(zi, b"")
        zi = zipfile.ZipInfo(info.filename, date_time=info.date_time)
        zi.create_system = 3
        zi.external_attr = info.external_attr
        zi.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(zi, mac.read(info.filename))
    for src, name, mode in [(os.path.join(builds, "windows/Last Light.exe"), "Last Light.exe", 0o100755), (os.path.join(builds, "windows/Last Light.pck"), "Last Light.pck", 0o100644), ("README.txt", "README.txt", 0o100644)]:
        zi = zipfile.ZipInfo.from_file(os.path.join(root, src), name)
        zi.create_system = 3
        zi.external_attr = mode << 16
        zi.compress_type = zipfile.ZIP_DEFLATED
        with open(os.path.join(root, src), "rb") as f:
            data = f.read()
        if name == "README.txt":
            data = data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
        z.writestr(zi, data)
z = zipfile.ZipFile(out)
for i in z.infolist():
    print(oct(i.external_attr >> 16), i.file_size, i.filename)
print("zip bytes", os.path.getsize(out))
