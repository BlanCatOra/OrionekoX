#!/usr/bin/env python3
"""Normalize the prebuilt proot DT_NEEDED name to its Android APK filename.

Android packages libtalloc.so; the arm64 Termux prebuilt still requests
libtalloc.so.2. Rewrite only that ELF dynamic string, without moving sections.
The x86_64 prebuilt already requests the APK filename. No rootfs data is changed.
"""
from pathlib import Path
import struct


def needed_strings(data):
    if data[:6] != b'\x7fELF\x02\x01':
        raise ValueError('Expected a little-endian ELF64 prebuilt')
    phoff = struct.unpack_from('<Q', data, 32)[0]
    phsize, phnum = struct.unpack_from('<HH', data, 54)
    headers = [struct.unpack_from('<IIQQQQQQ', data, phoff + i * phsize)
               for i in range(phnum)]
    dynamic = next(h for h in headers if h[0] == 2)
    entries = []
    for off in range(dynamic[2], dynamic[2] + dynamic[5], 16):
        tag, value = struct.unpack_from('<QQ', data, off)
        if tag == 0:
            break
        entries.append((tag, value))
    table = next(v for t, v in entries if t == 5)
    load = next(h for h in headers if h[0] == 1 and h[3] <= table < h[3] + h[5])
    start = load[2] + table - load[3]
    return [(start + v, data[start + v:data.index(0, start + v)].decode('ascii'))
            for t, v in entries if t == 1]


def normalize(path):
    data = bytearray(path.read_bytes())
    changed = False
    for off, name in needed_strings(data):
        if name == 'libtalloc.so.2':
            replacement = b'libtalloc.so'
            data[off:off + len(name) + 1] = replacement + bytes(len(name) + 1 - len(replacement))
            changed = True
    if changed:
        path.write_bytes(data)
    names = [name for off, name in needed_strings(data)]
    assert 'libtalloc.so' in names and 'libtalloc.so.2' not in names
    for name in names:
        if name != 'libc.so' and not (path.parent / name).is_file():
            raise ValueError(f'Missing packaged dependency: {name}')
    print(path.parent.name, 'updated' if changed else 'already normalized', names)


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[1] / 'flutter/android/app/src/main/jniLibs'
    for abi in ['arm64-v8a', 'x86_64']:
        normalize(root / abi / 'libproot.so')
