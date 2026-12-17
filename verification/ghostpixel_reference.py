#!/usr/bin/env python3
"""
Verification mirror for GhostPixel.asm.

This file is NOT part of the submitted MASM program and the assembly does not
depend on it. It implements exactly the same frame, packing, checksum,
DJB2/LCG/XOR/ROL cipher and coprime-stride embedding so the algorithm and the
sample BMP files can be tested on a machine without Visual Studio/Irvine32.
"""

from __future__ import annotations

import math
import struct
from pathlib import Path

MAX_FILE_SIZE = 399_360
MAX_MESSAGE = 2_000
FRAME_HEADER = 8
MASK32 = 0xFFFF_FFFF

DEMO_MESSAGE = "GhostPixel hides this message inside the pixels."
DEMO_PASSPHRASE = "GhostPixelDemo"


def djb2(passphrase: str) -> int:
    value = 5381
    for char in passphrase.encode("ascii"):
        value = ((value * 33) + char) & MASK32
    return value


def pack_7bit(message: str) -> bytes:
    raw = message.encode("ascii")
    if not 1 <= len(raw) <= MAX_MESSAGE:
        raise ValueError("message length must be 1..2000")
    if any(byte < 32 or byte > 126 for byte in raw):
        raise ValueError("message must be printable ASCII")

    output = bytearray()
    accumulator = 0
    valid_bits = 0
    for byte in raw:
        accumulator |= byte << valid_bits
        valid_bits += 7
        while valid_bits >= 8:
            output.append(accumulator & 0xFF)
            accumulator >>= 8
            valid_bits -= 8
    if valid_bits:
        output.append(accumulator & 0xFF)
    return bytes(output)


def unpack_7bit(packed: bytes, length: int) -> str:
    output = bytearray()
    accumulator = 0
    valid_bits = 0
    index = 0
    while len(output) < length:
        while valid_bits < 7:
            accumulator |= packed[index] << valid_bits
            index += 1
            valid_bits += 8
        char = accumulator & 0x7F
        if char < 32 or char > 126:
            raise ValueError("recovered data is not printable ASCII")
        output.append(char)
        accumulator >>= 7
        valid_bits -= 7
    return output.decode("ascii")


def checksum(data: bytes) -> int:
    sum1 = 0
    sum2 = 0
    for byte in data:
        sum1 = (sum1 + byte) % 255
        sum2 = (sum2 + sum1) % 255
    return (sum2 << 8) | sum1


def rol8(value: int, count: int) -> int:
    return ((value << count) | (value >> (8 - count))) & 0xFF


def ror8(value: int, count: int) -> int:
    return ((value >> count) | (value << (8 - count))) & 0xFF


class Cipher:
    """Stateful cipher so header and payload can be processed separately."""

    def __init__(self, passphrase: str):
        self.state = (djb2(passphrase) ^ 0x9E3779B9) & MASK32
        if self.state == 0:
            self.state = 0xA5A5A5A5
        self.index = 0

    def _next_key(self) -> int:
        self.state = (self.state * 1_664_525 + 1_013_904_223) & MASK32
        return self.state >> 24

    def encrypt(self, data: bytes) -> bytes:
        output = bytearray()
        for byte in data:
            mixed = byte ^ self._next_key()
            output.append(rol8(mixed, (self.index % 7) + 1))
            self.index += 1
        return bytes(output)

    def decrypt(self, data: bytes) -> bytes:
        output = bytearray()
        for byte in data:
            unrotated = ror8(byte, (self.index % 7) + 1)
            output.append(unrotated ^ self._next_key())
            self.index += 1
        return bytes(output)


def derive_positions(passphrase: str, pixel_bytes: int) -> tuple[int, int]:
    if pixel_bytes <= 1:
        raise ValueError("image has too few pixel bytes")
    value = djb2(passphrase)
    start = value % pixel_bytes
    candidate = ((value >> 16) % (pixel_bytes - 1)) + 1
    while math.gcd(candidate, pixel_bytes) != 1:
        candidate += 1
        if candidate >= pixel_bytes:
            candidate = 1
    return start, candidate


def positions(start: int, stride: int, pixel_bytes: int, count: int) -> list[int]:
    result = []
    current = start
    for _ in range(count):
        result.append(current)
        current += stride
        if current >= pixel_bytes:
            current -= pixel_bytes
    return result


def parse_bmp(data: bytes) -> dict[str, int]:
    if len(data) > MAX_FILE_SIZE:
        raise ValueError("file is larger than 390 KiB")
    if len(data) < 54:
        raise ValueError("file is too small for a BMP header")

    bf_type, bf_size, _res1, _res2, pixel_offset = struct.unpack_from(
        "<2sIHHI", data, 0
    )
    (
        dib_size,
        width,
        height,
        planes,
        bit_count,
        compression,
        _image_size,
        _x_ppm,
        _y_ppm,
        _colours_used,
        _colours_important,
    ) = struct.unpack_from("<IiiHHIIiiII", data, 14)

    if bf_type != b"BM":
        raise ValueError("missing BM signature")
    if bf_size != len(data):
        raise ValueError("header file size does not match actual file size")
    if dib_size < 40:
        raise ValueError("DIB header smaller than 40 bytes")
    if planes != 1:
        raise ValueError("colour planes must be 1")
    if bit_count != 24:
        raise ValueError("only 24-bit BMP is supported")
    if compression != 0:
        raise ValueError("compressed BMP is not supported")
    if width <= 0 or width % 4 != 0:
        raise ValueError("width must be positive and a multiple of 4")
    if height == 0:
        raise ValueError("height cannot be zero")
    if pixel_offset < 54 or pixel_offset >= len(data):
        raise ValueError("pixel offset outside file")

    pixel_bytes = width * abs(height) * 3
    if pixel_offset + pixel_bytes > len(data):
        raise ValueError("pixel data extends beyond file")

    capacity_bytes = pixel_bytes // 8
    capacity_chars = (
        ((capacity_bytes - FRAME_HEADER) * 8) // 7
        if capacity_bytes > FRAME_HEADER
        else 0
    )
    return {
        "file_bytes": len(data),
        "width": width,
        "height": height,
        "pixel_offset": pixel_offset,
        "pixel_bytes": pixel_bytes,
        "capacity_bytes": capacity_bytes,
        "capacity_chars": capacity_chars,
        "usable_chars": min(capacity_chars, MAX_MESSAGE),
    }


def embed(data: bytes, message: str, passphrase: str) -> bytes:
    info = parse_bmp(data)
    packed = pack_7bit(message)
    frame = (
        b"GHPX"
        + struct.pack("<HH", len(message), checksum(packed))
        + packed
    )
    if len(frame) > info["capacity_bytes"]:
        raise ValueError(
            f"message too long: frame needs {len(frame)} bytes, "
            f"image capacity is {info['capacity_bytes']} bytes"
        )

    encrypted = Cipher(passphrase).encrypt(frame)
    start, stride = derive_positions(passphrase, info["pixel_bytes"])
    output = bytearray(data)
    bit_positions = positions(
        start, stride, info["pixel_bytes"], len(encrypted) * 8
    )

    for bit_index, position in enumerate(bit_positions):
        bit = (encrypted[bit_index // 8] >> (bit_index % 8)) & 1
        target = info["pixel_offset"] + position
        output[target] = (output[target] & 0xFE) | bit
    return bytes(output)


def extract(data: bytes, passphrase: str) -> str:
    info = parse_bmp(data)
    start, stride = derive_positions(passphrase, info["pixel_bytes"])
    current = start

    def take_bytes(count: int) -> bytes:
        nonlocal current
        output = bytearray(count)
        for bit_index in range(count * 8):
            target = info["pixel_offset"] + current
            bit = data[target] & 1
            if bit:
                output[bit_index // 8] |= 1 << (bit_index % 8)
            current += stride
            if current >= info["pixel_bytes"]:
                current -= info["pixel_bytes"]
        return bytes(output)

    cipher = Cipher(passphrase)
    header = cipher.decrypt(take_bytes(FRAME_HEADER))
    if header[:4] != b"GHPX":
        raise ValueError("wrong passphrase or no GhostPixel message")

    message_length, expected_checksum = struct.unpack_from("<HH", header, 4)
    if not 1 <= message_length <= MAX_MESSAGE:
        raise ValueError("invalid hidden length field")

    packed_length = (message_length * 7 + 7) // 8
    if FRAME_HEADER + packed_length > info["capacity_bytes"]:
        raise ValueError("hidden frame exceeds image capacity")

    packed = cipher.decrypt(take_bytes(packed_length))
    if checksum(packed) != expected_checksum:
        raise ValueError("hidden data checksum failed")
    return unpack_7bit(packed, message_length)


def make_sample_bmp(width: int = 128, height: int = 128) -> bytes:
    """Create a deterministic 24-bit gradient BMP with a 54-byte header."""
    pixel_bytes = width * height * 3
    file_size = 54 + pixel_bytes
    file_header = struct.pack("<2sIHHI", b"BM", file_size, 0, 0, 54)
    dib_header = struct.pack(
        "<IiiHHIIiiII",
        40,
        width,
        height,
        1,
        24,
        0,
        pixel_bytes,
        2835,
        2835,
        0,
        0,
    )

    pixels = bytearray()
    # Positive-height BMP rows are stored bottom-to-top, pixels as BGR.
    for file_row in range(height):
        y = height - 1 - file_row
        for x in range(width):
            red = (x * 255) // max(width - 1, 1)
            green = (y * 255) // max(height - 1, 1)
            blue = ((x + y) * 255) // max(width + height - 2, 1)
            pixels.extend((blue, green, red))
    return file_header + dib_header + bytes(pixels)


def expect_failure(label: str, callback) -> str:
    try:
        callback()
    except ValueError as error:
        return f"PASS {label}: {error}"
    raise AssertionError(f"{label} unexpectedly succeeded")


def run_tests(project_dir: Path) -> list[str]:
    results: list[str] = []
    sample = make_sample_bmp()
    info = parse_bmp(sample)
    assert info == {
        "file_bytes": 49_206,
        "width": 128,
        "height": 128,
        "pixel_offset": 54,
        "pixel_bytes": 49_152,
        "capacity_bytes": 6_144,
        "capacity_chars": 7_012,
        "usable_chars": 2_000,
    }
    results.append(
        "PASS header/capacity: 128x128, offset 54, pixel bytes 49152, "
        "theoretical capacity 7012 chars, usable capacity 2000 chars"
    )

    messages = [
        "A",
        DEMO_MESSAGE,
        "Punctuation! Numbers 12345, symbols #@$% and spaces.",
        ("GhostPixel-2000 " * 125)[:2000],
    ]
    for message in messages:
        stego = embed(sample, message, DEMO_PASSPHRASE)
        recovered = extract(stego, DEMO_PASSPHRASE)
        assert recovered == message
    results.append(
        "PASS round-trip: 1 char, demo sentence, punctuation and 2000 chars"
    )

    packed_2000 = pack_7bit(messages[-1])
    assert len(packed_2000) == 1750
    results.append("PASS 7-bit packing: 2000 chars -> 1750 packed bytes")

    stego = embed(sample, DEMO_MESSAGE, DEMO_PASSPHRASE)
    results.append(
        expect_failure(
            "wrong passphrase rejected",
            lambda: extract(stego, "WrongPassphrase"),
        )
    )
    results.append(
        expect_failure(
            "clean image rejected",
            lambda: extract(sample, DEMO_PASSPHRASE),
        )
    )

    assert len(stego) == len(sample)
    assert stego[:54] == sample[:54]
    differences = [abs(a - b) for a, b in zip(sample, stego)]
    assert max(differences) <= 1
    changed = sum(1 for value in differences if value)
    frame_bits = (FRAME_HEADER + len(pack_7bit(DEMO_MESSAGE))) * 8
    results.append(
        f"PASS visual safety: same size/header, max byte change "
        f"{max(differences)}, {changed} of {frame_bits} touched bytes changed"
    )

    start, stride = derive_positions(DEMO_PASSPHRASE, info["pixel_bytes"])
    visited = positions(start, stride, info["pixel_bytes"], frame_bits)
    assert math.gcd(stride, info["pixel_bytes"]) == 1
    assert len(set(visited)) == len(visited)
    results.append(
        f"PASS stride: start {start}, stride {stride}, "
        f"GCD(stride, pixelBytes)=1, no repeated position"
    )

    small = make_sample_bmp(16, 16)
    small_before = bytes(small)
    results.append(
        expect_failure(
            "over-capacity message rejected",
            lambda: embed(small, "X" * 200, DEMO_PASSPHRASE),
        )
    )
    assert small == small_before
    results.append("PASS capacity failure leaves the input bytes unchanged")

    bad_width = bytearray(sample)
    struct.pack_into("<i", bad_width, 18, 127)
    results.append(
        expect_failure(
            "width not multiple of 4 rejected",
            lambda: parse_bmp(bytes(bad_width)),
        )
    )

    bad_bpp = bytearray(sample)
    struct.pack_into("<H", bad_bpp, 28, 32)
    results.append(
        expect_failure(
            "32-bit BMP rejected",
            lambda: parse_bmp(bytes(bad_bpp)),
        )
    )

    generated_dir = project_dir / "verification" / "generated"
    generated_dir.mkdir(parents=True, exist_ok=True)
    (generated_dir / "sample_input.bmp").write_bytes(sample)
    (generated_dir / "ghostpixel_output.bmp").write_bytes(stego)
    assert extract(stego, DEMO_PASSPHRASE) == DEMO_MESSAGE
    results.append(
        "PASS sample files written: sample_input.bmp and "
        "ghostpixel_output.bmp"
    )
    results.append(
        f'DEMO extraction: passphrase "{DEMO_PASSPHRASE}" -> "{DEMO_MESSAGE}"'
    )
    return results


def main() -> None:
    project_dir = Path(__file__).resolve().parent.parent
    results = run_tests(project_dir)
    report = "\n".join(results) + "\n"
    (Path(__file__).resolve().parent / "test_results.txt").write_text(
        report, encoding="utf-8"
    )
    print(report, end="")


if __name__ == "__main__":
    main()
