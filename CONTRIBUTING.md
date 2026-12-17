# Contributing to GhostPixel

GhostPixel is a computer-organization lab project with a strict compatibility
contract between the Assembly program and the live browser core.

## Before changing the algorithm

Read:

- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)
- [`docs/ALGORITHM.md`](docs/ALGORITHM.md)
- [`docs/TESTING.md`](docs/TESTING.md)

Changes to the frame layout, packing order, checksum, hash, cipher, stride
derivation or bit order break compatibility with existing stego images. Such a
change needs a new format version, updated documentation and updated tests in
both implementations.

## Development checks

Run the browser-core tests:

```bash
node --test tests/ghostpixel-core.test.mjs
```

Run the Python reference verification:

```bash
python3 verification/ghostpixel_reference.py
```

For Assembly changes, also build `src/GhostPixel.asm` in Visual Studio using
the Win32/x86 platform and Irvine32. Test embedding, extraction, wrong
passphrase, clean image, over-capacity and DumpMem comparison manually.

## Pull request expectations

- Explain the problem and the change clearly.
- Keep the Assembly and browser implementations compatible.
- Add or update tests for behaviour changes.
- Do not commit generated BMP files, Visual Studio build output or local
  Irvine32 libraries.
- Do not present the educational XOR/ROL cipher as production-grade security.
