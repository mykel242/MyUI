#!/usr/bin/env python3
"""make_corner.py -- draws MyUI/Textures/corner.tga, a white quarter disc.

A panel's four soft corners are this one file, turned (Theme.lua). White, so
the palette colours it; smooth, from 8x8 samples a pixel. Standard library only.
"""
import struct
from pathlib import Path

N, S = 64, 8
OUT = Path(__file__).resolve().parent.parent / "MyUI" / "Textures" / "corner.tga"


def cover(x, y):      # the disc's centre is the bottom right corner
    hit = sum((N - x - (i + .5) / S) ** 2 + (N - y - (j + .5) / S) ** 2 <= N * N
              for i in range(S) for j in range(S))
    return round(255 * hit / (S * S))


head = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, N, N, 32, 0x08)   # 32 bit, bottom row first
OUT.write_bytes(head + b"".join(bytes((255, 255, 255, cover(x, y))) for y in reversed(range(N)) for x in range(N)))
print(OUT.name, OUT.stat().st_size)
