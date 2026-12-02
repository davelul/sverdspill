#!/usr/bin/env python3
"""Krymper teksturene inne i en .glb-fil til maks 1024 x 1024.

Meshy lager teksturer på 4096 x 4096, som gjør filene på over 40 MB.
Spillet bruker uansett maks 1024, så dette sparer plass og nedlastingstid.

Bruk:  python3 tools/shrink_glb.py assets/models/helt_01.glb [flere filer ...]
       python3 tools/shrink_glb.py --max 512 assets/models/goblin_hode.glb
       (--max 512 passer for små ting som løse kroppsdeler)
Krever Pillow (pip install pillow).
"""
import io
import json
import struct
import sys

from PIL import Image

MAX_SIZE = 1024


def shrink(path: str) -> None:
    data = open(path, "rb").read()
    magic, version, _total = struct.unpack("<4sII", data[:12])
    assert magic == b"glTF" and version == 2, "ikke en glb-fil (versjon 2)"
    json_len = struct.unpack("<I", data[12:16])[0]
    gltf = json.loads(data[20:20 + json_len])
    bin_start = 20 + json_len + 8
    bin_len = struct.unpack("<I", data[20 + json_len:24 + json_len])[0]
    blob = data[bin_start:bin_start + bin_len]

    views = gltf["bufferViews"]
    chunks = [blob[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]] for v in views]

    changed = False
    for image in gltf.get("images", []):
        if "bufferView" not in image:
            continue
        idx = image["bufferView"]
        img = Image.open(io.BytesIO(chunks[idx]))
        if max(img.size) <= MAX_SIZE:
            continue
        scale = MAX_SIZE / max(img.size)
        new_size = (max(1, round(img.width * scale)), max(1, round(img.height * scale)))
        small = img.resize(new_size, Image.LANCZOS)
        out = io.BytesIO()
        small.save(out, format="PNG", optimize=True)
        chunks[idx] = out.getvalue()
        image["mimeType"] = "image/png"
        print(f"  {image.get('name', 'bilde')}: {img.size} -> {new_size}")
        changed = True

    if not changed:
        print(f"{path}: allerede liten nok")
        return

    new_blob = bytearray()
    for view, chunk in zip(views, chunks):
        while len(new_blob) % 4:
            new_blob.append(0)
        view["byteOffset"] = len(new_blob)
        view["byteLength"] = len(chunk)
        new_blob += chunk
    while len(new_blob) % 4:
        new_blob.append(0)
    gltf["buffers"][0]["byteLength"] = len(new_blob)

    new_json = json.dumps(gltf, separators=(",", ":")).encode()
    while len(new_json) % 4:
        new_json += b" "
    total = 12 + 8 + len(new_json) + 8 + len(new_blob)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, total))
        f.write(struct.pack("<I4s", len(new_json), b"JSON"))
        f.write(new_json)
        f.write(struct.pack("<I4s", len(new_blob), b"BIN\0"))
        f.write(new_blob)
    print(f"{path}: {len(data) / 1e6:.1f} MB -> {total / 1e6:.1f} MB")


if __name__ == "__main__":
    args = sys.argv[1:]
    if len(args) >= 2 and args[0] == "--max":
        MAX_SIZE = int(args[1])
        args = args[2:]
    for p in args:
        shrink(p)
