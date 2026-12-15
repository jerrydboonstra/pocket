#!/usr/bin/env bash
# Tests for the pictures in this repo: every PNG is whole (each chunk's CRC right, IEND last, nothing after it) and holds
# only its image (IHDR, PLTE, tRNS, IDAT, IEND chunks), so no EXIF, text, XMP, colour profile, time or orientation data
# from a capture reaches the public repo; and in a picture cut from a capture (assets/push-*.png) the corner is clear (rounded,
# like the others beside it) and a clear pixel carries no colour, so nothing cut away hides under it (8- or 16-bit RGBA and grey-alpha are read; another kind with clear pixels
# is refused; an opaque one has no clear pixel to hide under, and its square corner refuses it). Drawn pictures are not checked for that: nothing hides under their edges.
# Run with: bash tests/unit-readme-images.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
python3 -I - "$here/.." <<'PY'
import pathlib
import struct
import sys
import tempfile
import zlib

root = pathlib.Path(sys.argv[1]).resolve()
allowed = {b"IHDR", b"PLTE", b"tRNS", b"IDAT", b"IEND"}
fail = 0


def pictures(top):
    """The PNGs under <top>, the ones in a .git folder of its own left out."""
    return sorted(p for p in top.rglob("*.png") if ".git" not in p.relative_to(top).parts)


pngs = pictures(root)


def chunks(data):
    """The PNG's chunks as (kind, payload), or a string saying what is wrong with it."""
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        return "not a PNG"
    out, i = [], 8
    while i < len(data):
        if i + 12 > len(data):
            return "a chunk cut short"
        length, kind = struct.unpack(">I4s", data[i:i + 8])
        end = i + 12 + length
        if end > len(data):
            return f"its {kind.decode('latin-1')} chunk cut short"
        payload = data[i + 8:i + 8 + length]
        if zlib.crc32(kind + payload) != struct.unpack(">I", data[end - 4:end])[0]:
            return f"its {kind.decode('latin-1')} chunk's CRC is wrong"
        out.append((kind, payload))
        i = end
        if kind == b"IEND":
            break
    if not out or out[-1][0] != b"IEND":
        return "no IEND"
    if i != len(data):
        return f"{len(data) - i} bytes after IEND"
    return out


def coloured_clear_pixels(found):
    """How many fully clear pixels carry colour; a string saying why it can't tell, for an encoding it doesn't read.
    Opaque pictures (grey, RGB or palette with no tRNS) have no clear pixel, so they pass as 0."""
    width, height, depth, kind, _, _, interlace = struct.unpack(">IIBBBBB", found[0][1])
    has_trns = any(k == b"tRNS" for k, _ in found)
    if kind in (0, 2, 3) and not has_trns:
        return 0
    if kind not in (4, 6) or has_trns or depth not in (8, 16) or interlace:
        return f"colour type {kind}, depth {depth}{', interlaced' if interlace else ''}{', tRNS' if has_trns else ''}"
    channels = 2 if kind == 4 else 4
    bpp = channels * depth // 8
    stride = width * bpp
    asize = depth // 8
    raw = zlib.decompress(b"".join(p for k, p in found if k == b"IDAT"))
    prev, count = bytearray(stride), 0
    for y in range(height):
        start = y * (stride + 1)
        f, line = raw[start], bytearray(raw[start + 1:start + 1 + stride])
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b, c = prev[x], (prev[x - bpp] if x >= bpp else 0)
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + b) & 255
            elif f == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        for x in range(0, stride, bpp):
            pixel = line[x:x + bpp]
            if not any(pixel[bpp - asize:]) and any(pixel[:bpp - asize]):
                count += 1
        prev = line
    return count


def square_corner(found):
    """Whether the picture's top left pixel shows: a capture's card has rounded corners, so that pixel is clear.
    The first pixel of the first row is stored as itself under every PNG filter."""
    _, _, depth, kind, _, _, _ = struct.unpack(">IIBBBBB", found[0][1])
    if kind not in (4, 6):
        return True
    size = depth // 8
    bpp = (2 if kind == 4 else 4) * size
    raw = zlib.decompress(b"".join(p for k, p in found if k == b"IDAT"))
    return any(raw[1 + bpp - size:1 + bpp])


def problems(path, name):
    """What is wrong with one PNG, as lines; none when it passes."""
    found = chunks(path.read_bytes())
    if isinstance(found, str):
        return [found]
    out = []
    extra = sorted({k.decode("latin-1") for k, _ in found} - {k.decode() for k in allowed})
    if extra:
        out.append(f"holds {', '.join(extra)} besides the image")
    if name.parent.as_posix() == "assets" and name.name.startswith("push-"):
        coloured = coloured_clear_pixels(found)
        if isinstance(coloured, str):
            out.append(f"the check cannot read this kind of picture ({coloured}): write it as 8- or 16-bit RGBA, or opaque")
        elif coloured:
            out.append(f"{coloured} clear pixels still carry colour")
        if square_corner(found):
            out.append("its top left corner is not clear: a capture's corners are rounded")
    return out


def planted(width, depth, kind, pixels):
    """A one-row PNG, every row filter 0, for the self-test."""
    def chunk(k, payload):
        return struct.pack(">I", len(payload)) + k + payload + struct.pack(">I", zlib.crc32(k + payload))
    ihdr = struct.pack(">IIBBBBB", width, 1, depth, kind, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(b"\x00" + pixels))
            + chunk(b"IEND", b""))


if not pngs:
    print("FAIL no PNG found to check")
    sys.exit(1)
for path in pngs:
    for problem in problems(path, path.relative_to(root)):
        print(f"FAIL {path.relative_to(root)}: {problem}")
        fail = 1
# the self-test: a capture the check must refuse, 16-bit RGBA with colour under a fully clear pixel
with tempfile.TemporaryDirectory() as tmp:
    bad = pathlib.Path(tmp) / "push-planted.png"
    bad.write_bytes(planted(1, 16, 6, struct.pack(">HHHH", 65535, 0, 0, 0)))
    if not problems(bad, pathlib.PurePosixPath("assets/push-planted.png")):
        print("FAIL self-test: a 16-bit RGBA capture with colour under a clear pixel passed")
        fail = 1
    # and a clean one with a square corner, which must be refused too
    square = pathlib.Path(tmp) / "push-square.png"
    square.write_bytes(planted(1, 8, 6, bytes((255, 255, 255, 255))))
    if not problems(square, pathlib.PurePosixPath("assets/push-square.png")):
        print("FAIL self-test: a capture with a square corner passed")
        fail = 1
    # and one it must take: 16-bit RGBA whose clear corner pixel carries no colour
    good = pathlib.Path(tmp) / "push-clean.png"
    good.write_bytes(planted(2, 16, 6, struct.pack(">HHHHHHHH", 0, 0, 0, 0, 65535, 0, 0, 65535)))
    if problems(good, pathlib.PurePosixPath("assets/push-clean.png")):
        print("FAIL self-test: a clean 16-bit RGBA capture was refused")
        fail = 1
    # a checkout that itself sits under a .git folder still shows its pictures, and not those in its own .git
    top = pathlib.Path(tmp) / ".git" / "checkout"
    for name in ("assets/in.png", ".git/out.png"):
        (top / name).parent.mkdir(parents=True, exist_ok=True)
        (top / name).write_bytes(good.read_bytes())
    seen = [p.relative_to(top).as_posix() for p in pictures(top)]
    if seen != ["assets/in.png"]:
        print(f"FAIL self-test: a checkout under a .git folder shows {seen}, not its one picture")
        fail = 1
print(f"ok   {len(pngs)} PNGs are whole and hold only their image; no colour under the captures' clear pixels" if not fail else "")
sys.exit(fail)
PY
