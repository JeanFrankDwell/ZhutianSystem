"""Download only the Windows x86_64 export templates from the official Godot 4.8 tpz using HTTP Range reads.

Usage: python -I tools/install_export_templates.py
Installs into %APPDATA%/Godot/export_templates/4.8.stable/.
"""
import os
import struct
import sys
import urllib.request
import zlib

URL = "https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz"
VERSION_DIR = "4.8.stable"
WANTED = [
    "templates/version.txt",
    "templates/windows_release_x86_64.exe",
    "templates/windows_release_x86_64_console.exe",
    "templates/windows_debug_x86_64.exe",
    "templates/windows_debug_x86_64_console.exe",
]


def fetch(url, start, end):
    req = urllib.request.Request(url, headers={"Range": "bytes=%d-%d" % (start, end), "User-Agent": "GodotTemplateFetcher/1.0"})
    with urllib.request.urlopen(req, timeout=120) as r:
        data = r.read()
        cr = r.headers.get("Content-Range", "")
        return data, cr


def main():
    _, cr = fetch(URL, 0, 0)
    total = int(cr.split("/")[-1])
    print("archive bytes:", total)
    tail, _ = fetch(URL, max(0, total - 131072), total - 1)
    i = tail.rfind(b"PK\x05\x06")
    if i < 0:
        raise SystemExit("EOCD not found")
    e_disk, cd_disk, e_total, entries, cd_size, cd_off, clen = struct.unpack_from("<HHHHIIH", tail, i + 4)
    if entries == 0xFFFF or cd_size == 0xFFFFFFFF or cd_off == 0xFFFFFFFF:
        j = tail.rfind(b"PK\x06\x07")
        z_off = struct.unpack_from("<Q", tail, j + 8)[0]
        z, _ = fetch(URL, z_off, z_off + 55)
        entries = struct.unpack_from("<Q", z, 32)[0]
        cd_size = struct.unpack_from("<Q", z, 40)[0]
        cd_off = struct.unpack_from("<Q", z, 48)[0]
    print("entries:", entries, "cd:", cd_off, cd_size)
    cd, _ = fetch(URL, cd_off, cd_off + cd_size - 1)
    p = 0
    found = {}
    while p < len(cd) and cd[p:p + 4] == b"PK\x01\x02":
        (sig, vm, vn, flag, meth, mt, md, crc, csize, usize, nlen, elen, clen2, disk2, ia, ea, lho) = struct.unpack_from("<4sHHHHHHIIIHHHHHII", cd, p)
        name = cd[p + 46:p + 46 + nlen].decode("utf-8", "replace")
        if name in WANTED:
            found[name] = (meth, csize, usize, lho)
        p += 46 + nlen + elen + clen2
    dest = os.path.join(os.environ.get("APPDATA", os.path.expanduser("~")), "Godot", "export_templates", VERSION_DIR)
    os.makedirs(dest, exist_ok=True)
    for name in WANTED:
        if name not in found:
            print("missing in archive:", name)
            continue
        meth, csize, usize, lho = found[name]
        lh, _ = fetch(URL, lho, lho + 29)
        if lh[:4] != b"PK\x03\x04":
            raise SystemExit("bad local header for " + name)
        nl, el = struct.unpack_from("<HH", lh, 26)
        data_off = lho + 30 + nl + el
        comp, _ = fetch(URL, data_off, data_off + csize - 1)
        if meth == 8:
            raw = zlib.decompress(comp, -15)
        elif meth == 0:
            raw = comp
        else:
            raise SystemExit("unsupported method %d for %s" % (meth, name))
        if len(raw) != usize:
            raise SystemExit("size mismatch %s: %d != %d" % (name, len(raw), usize))
        out_name = os.path.basename(name)
        out_path = os.path.join(dest, out_name)
        with open(out_path, "wb") as f:
            f.write(raw)
        print("installed", out_path, usize, "bytes")


if __name__ == "__main__":
    main()
