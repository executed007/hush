"""Adds a library to a thin arm64 Mach-O's load list. Usage: add_library.py <binary> <load path>"""
import struct
import sys

binary, path = sys.argv[1], sys.argv[2].encode()
data = bytearray(open(binary, "rb").read())
magic, _, _, _, count, size, _, _ = struct.unpack_from("<8I", data)
assert magic == 0xFEEDFACF, "expected a thin 64-bit binary"
offset, first = 32, len(data)
for _ in range(count):
    cmd, length = struct.unpack_from("<2I", data, offset)
    if cmd == 0x19:  # LC_SEGMENT_64: find where the first section's bytes begin
        for s in range(struct.unpack_from("<I", data, offset + 64)[0]):
            start = struct.unpack_from("<I", data, offset + 72 + s * 80 + 48)[0]
            if start:
                first = min(first, start)
    offset += length
length = (24 + len(path) + 8) & ~7
assert offset + length <= first, "no room for another library"
assert not any(data[offset:offset + length]), "space after the load list is in use"
struct.pack_into("<6I", data, offset, 0xC, length, 24, 0, 0x10000, 0x10000)  # LC_LOAD_DYLIB
data[offset + 24:offset + 24 + len(path)] = path
struct.pack_into("<2I", data, 16, count + 1, size + length)
open(binary, "wb").write(data)
