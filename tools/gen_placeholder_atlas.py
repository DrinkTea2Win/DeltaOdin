import os
import struct
import zlib


def chunk(tag: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_png(path: str, width: int, height: int, rgb_bytes: bytes) -> None:
    directory = os.path.dirname(path)
    if directory:
        os.makedirs(directory, exist_ok=True)
    raw = bytearray()
    stride = width * 3
    for y in range(height):
        raw.append(0)
        raw.extend(rgb_bytes[y * stride : (y + 1) * stride])
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def main() -> None:
    tile = 16
    tiles = [
        (128, 128, 128),  # stone
        (134, 96, 67),    # dirt
        (86, 152, 62),    # grass
    ]
    width = tile * len(tiles)
    height = tile
    buf = bytearray()
    for y in range(height):
        for t_idx, (r, g, b) in enumerate(tiles):
            for x in range(tile):
                delta = (((x * 13 + y * 29 + t_idx * 7) % 17) - 8) * 2
                buf.extend((
                    max(0, min(255, r + delta)),
                    max(0, min(255, g + delta)),
                    max(0, min(255, b + delta)),
                ))
    out = "assets/placeholder_atlas.png"
    write_png(out, width, height, bytes(buf))
    print(f"Generated {out} ({width}x{height})")


if __name__ == "__main__":
    main()
