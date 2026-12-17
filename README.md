# GhostPixel

![GhostPixel logo](assets/logo.svg)

**Low-Level Steganography & Cryptographic Vault**  
x86 MASM · Irvine32 · 24-bit BMP · LSB embedding

**Live demo:** https://solohackerzorg.github.io/ghostpixel/

GhostPixel hides an encrypted ASCII message inside the pixel bytes of an
uncompressed 24-bit BMP image. The message is packed at seven bits per
character, wrapped in a validated frame, encrypted with a passphrase-derived
XOR/ROL cipher, and scattered through the image at a coprime stride. Extraction
reverses the complete pipeline and fails closed when the passphrase is wrong or
the image contains no GhostPixel frame.

The original project is a complete 32-bit x86 Assembly program for Visual
Studio and Irvine32. The live page is a byte-for-byte compatible browser core,
included so the algorithm can be demonstrated without a Windows lab setup.
Files and passphrases are processed locally in the browser and are never
uploaded.

## What is included

- Complete MASM/Irvine32 source in [`src/GhostPixel.asm`](src/GhostPixel.asm)
- Four-panel Assembly console dashboard with operations, telemetry, log,
  progress bar and live hex monitor
- BMP header inspection through a packed MASM `STRUCT`
- Hidden passphrase entry with `*` echo and RAM wiping after hashing
- 7-bit ASCII packing: 2,000 characters become 1,750 bytes
- DJB2 passphrase hash and LCG-derived XOR/ROL key stream
- Passphrase-derived start position and coprime embedding stride
- `GHPX` signature, length and checksum validation
- Capacity check before any pixel is changed
- DumpMem before/after memory comparison
- Fully dynamic realistic 3D live workspace with a projected pixel-vault scene,
  rotating six-face vault, pointer parallax, glass depth, dynamic lighting and
  operation-reactive particles for embedding, extraction and header inspection
- Clean and demo-stego sample generation
- JavaScript and Python verification suites
- Architecture, algorithm and testing documentation
- GitHub Actions continuous integration

## Live demonstration

Open the [live GhostPixel workspace](https://solohackerzorg.github.io/ghostpixel/).

The clean 128 × 128 sample loads automatically with a demo message and
passphrase filled in:

1. Press **Encrypt and hide message**.
2. Download `ghostpixel_output.bmp`, or press **Extract this output**.
3. Press **Extract and decrypt message** with the same passphrase.
4. Change the passphrase and try again. Extraction must fail.
5. Load the clean sample and try extraction. It must also fail.

The supplied demo stego image can also be loaded directly from the workspace.
Its passphrase is `GhostPixelDemo`, and it contains:

> GhostPixel hides this message inside the pixels.

## Assembly quick start

GhostPixel is a 32-bit program. Irvine32 will not link into an x64 target.

1. Install Irvine32, for example in `C:\Irvine`, and confirm that the folder
   contains `Irvine32.inc` and `Irvine32.lib`.
2. Create a Visual Studio **Empty Project** named `GhostPixel`.
3. Set the platform to **Win32 / x86**, not x64.
4. Enable **masm** under **Project > Build Dependencies > Build
   Customizations**.
5. Add [`src/GhostPixel.asm`](src/GhostPixel.asm) to the project.
6. Add the Irvine folder to **VC++ Directories > Include Directories** and
   **Library Directories**.
7. Add `Irvine32.lib` to **Linker > Input > Additional Dependencies**.
8. Set **Linker > System > SubSystem** to **Console** if Visual Studio has not
   already selected it.
9. Build and run with **Ctrl+F5**.

Generate `sample_input.bmp` from the live workspace or with the verification
script, then place it in the program's working directory or enter its full
path. Embedding writes `ghostpixel_output.bmp` in the working directory and
does not modify the input file.

## Scope

### Supported

- Uncompressed 24-bit BMP only
- Width must be a multiple of 4
- File size up to 390 KiB
- Printable ASCII messages from 1 to 2,000 characters
- Passphrases from 1 to 64 printable ASCII characters
- BMP header parsing and validation
- 7-bit packing before encryption
- Passphrase-based XOR + ROL encryption
- LSB embedding and extraction at scattered stride positions
- Capacity checking with needed and available bytes
- Four-panel dashboard, progress, log, hex monitor and DumpMem comparison
- Saving to a new output file

### Deliberately out of scope

- JPEG, PNG and other BMP formats
- AES, RSA or production-grade encryption
- Hiding files or images
- GUI, mouse or windowed Assembly interface
- Resistance to steganalysis tools
- Splitting a message across several images

## How it works

### BMP validation

The complete BMP is loaded into a RAM buffer. Registers act only as a sliding
window over that buffer. Validation checks:

- `BM` signature (`4D42h`)
- Header file size against the actual file
- DIB header size of at least 40 bytes
- One colour plane
- 24 bits per pixel
- Zero compression (`BI_RGB`)
- Positive width divisible by 4
- Non-zero height, including top-down BMPs
- Pixel offset and pixel-data bounds inside the file

Width divisible by 4 makes each row `width * 3` bytes, a multiple of 12, so BMP
scan lines have no padding bytes to skip.

### Capacity

```text
capacityBytes = floor(width * height * 3 / 8)
packedBytes   = ceil(messageCharacters * 7 / 8)
frameBytes    = 8 + packedBytes
```

For a 128 × 128 image:

```text
pixelBytes    = 128 * 128 * 3 = 49,152
capacityBytes = 49,152 / 8    = 6,144
capacityChars = floor((6,144 - 8) * 8 / 7) = 7,012
```

Without packing, the same image would hold about 6,136 characters after the
frame header. The project still enforces a 2,000-character message limit.

### Frame format

| Bytes | Contents |
|---:|---|
| 0–3 | Signature `GHPX` |
| 4–5 | Original message length, little-endian `WORD` |
| 6–7 | Fletcher-style checksum of the packed plaintext |
| 8 onwards | 7-bit packed message |

The complete frame, including `GHPX`, is encrypted.

### Cipher

The passphrase is hashed with DJB2:

```text
hash = 5381
hash = hash * 33 + character    for each passphrase character
```

An LCG key stream is derived from that hash:

```text
state = state * 1,664,525 + 1,013,904,223
key = top byte of state
cipherByte = ROL(plainByte XOR key, (index MOD 7) + 1)
```

Decryption applies ROR first and XOR second, continuing the same key stream
and byte index from header into payload.

### Stride embedding

For `N` pixel bytes, GhostPixel derives a start position and a stride from the
passphrase hash. The stride is adjusted until:

```text
GCD(stride, N) = 1
```

Positions therefore follow a full cycle through the pixel array without
repeating a byte. Each bit is embedded with:

```asm
and pixelByte, 0FEh
or  pixelByte, hiddenBit
```

Only bit 0 can change, so every touched pixel byte changes by at most ±1. The
BMP header, dimensions and file size remain unchanged.

### Safe extraction

Extraction first reads and decrypts only the 8-byte header. It verifies the
signature, length and frame capacity before continuing to the payload from the
next stride position and cipher byte. It then verifies the checksum and
printable-ASCII range before displaying the recovered message.

## Repository structure

```text
ghostpixel/
├── index.html                         Live GitHub Pages workspace
├── assets/
│   ├── css/styles.css
│   ├── favicon.svg
│   └── js/
│       ├── app.js                     Browser interface
│       └── ghostpixel-core.js         Compatible algorithm core
├── src/
│   └── GhostPixel.asm                 Complete MASM/Irvine32 program
├── docs/
│   ├── ARCHITECTURE.md
│   ├── ALGORITHM.md
│   ├── PROPOSAL.md
│   └── TESTING.md
├── tests/
│   └── ghostpixel-core.test.mjs
├── verification/
│   ├── ghostpixel_reference.py
│   └── test_results.txt
├── .github/workflows/ci.yml
├── CHANGELOG.md
├── CONTRIBUTING.md
└── SECURITY.md
```

## Verification

Run the browser-core tests:

```bash
node --test tests/ghostpixel-core.test.mjs
```

Run the independent Python reference verification:

```bash
python3 verification/ghostpixel_reference.py
```

The suites cover header and capacity calculations, 1-character and
2,000-character round-trips, punctuation, wrong-passphrase rejection,
clean-image rejection, over-capacity rejection, unsupported BMP rejection,
coprime-stride uniqueness, unchanged headers and the ±1 pixel-byte limit.

The Assembly source should also be built in Visual Studio with the course
Irvine32 installation as the final Windows toolchain check.

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Algorithm](docs/ALGORITHM.md)
- [Project proposal](docs/PROPOSAL.md)
- [Testing](docs/TESTING.md)
- [Changelog](CHANGELOG.md)
- [Contributing](CONTRIBUTING.md)
- [Security notes](SECURITY.md)

## Honest limitations

XOR + ROL is an educational cipher for demonstrating low-level bitwise
operations. It is not a replacement for AES, authenticated encryption or a
proper password-based key-derivation function. LSB steganography may also be
detected by specialist steganalysis. Those limits are part of the stated lab
scope and are documented rather than hidden.

## Author

**Muhammad Naseer**  
Founder and Chairperson, ASTRIV · Technologist, Educator, Founder, Director  
Islamabad, Pakistan

GitHub: [@solohackerzorg](https://github.com/solohackerzorg)
