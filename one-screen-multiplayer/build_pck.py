import hashlib
import os
import struct

ROOT = os.path.dirname(os.path.abspath(__file__))
PATCHES_DIR = os.path.join(ROOT, "patches")
OUT_PCK = os.path.join(ROOT, "one-screen-multiplayer.pck")

PCK_MAGIC = b"GDPC"
PCK_FORMAT_VERSION = 2
GODOT_MAJOR = 4
GODOT_MINOR = 1
GODOT_PATCH = 1
PCK_FLAGS = 0

def align_up(value: int, alignment: int = 16) -> int:
    rem = value % alignment
    return value if rem == 0 else value + (alignment - rem)

def build_pck():
    files = []
    for dirpath, _, filenames in os.walk(PATCHES_DIR):
        for fn in sorted(filenames):
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, PATCHES_DIR).replace("\\", "/")
            res_path = "res://" + rel
            with open(full, "rb") as f:
                data = f.read()
            files.append((res_path, data))

    header_base_size = 4 + 20 + 8 + 16 * 4 + 4
    dir_size = 0
    padded_paths = []
    for res_path, _ in files:
        raw_p = res_path.encode("utf-8")
        pad_len = align_up(len(raw_p) + 1, 4)
        padded_paths.append(raw_p + b"\x00" * (pad_len - len(raw_p)))
        dir_size += 4 + pad_len + 8 + 8 + 16 + 4

    files_base = align_up(header_base_size + dir_size, 16)

    offsets = []
    cur = 0
    for _, data in files:
        offsets.append(cur)
        cur = align_up(cur + len(data), 16)

    with open(OUT_PCK, "wb") as out:
        out.write(PCK_MAGIC)
        out.write(struct.pack("<IIIII", PCK_FORMAT_VERSION, GODOT_MAJOR, GODOT_MINOR, GODOT_PATCH, PCK_FLAGS))
        out.write(struct.pack("<Q", files_base))
        out.write(b"\x00" * (16 * 4))
        out.write(struct.pack("<I", len(files)))

        for i, (_, data) in enumerate(files):
            pp = padded_paths[i]
            md5 = hashlib.md5(data).digest()
            out.write(struct.pack("<I", len(pp)))
            out.write(pp)
            out.write(struct.pack("<QQ", offsets[i], len(data)))
            out.write(md5)
            out.write(struct.pack("<I", 0))

        pos = out.tell()
        if pos < files_base:
            out.write(b"\x00" * (files_base - pos))

        for i, (_, data) in enumerate(files):
            target = files_base + offsets[i]
            pos = out.tell()
            if pos < target:
                out.write(b"\x00" * (target - pos))
            out.write(data)

    print(f"Built {OUT_PCK} with {len(files)} file(s), size={os.path.getsize(OUT_PCK)} bytes")
    for res_path, data in files:
        print(f"  {res_path} ({len(data)} bytes)")

if __name__ == "__main__":
    build_pck()
