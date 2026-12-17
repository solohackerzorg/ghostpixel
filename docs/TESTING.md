# GhostPixel Testing

GhostPixel is verified at three levels:

1. JavaScript core tests for the live browser implementation.
2. An independent Python reference implementation.
3. Manual Visual Studio/Irvine32 build and demonstration checks for the
   Assembly program.

## Automated tests

### Browser core

```bash
node --test tests/ghostpixel-core.test.mjs
```

Coverage includes:

- 128 × 128 BMP header parsing
- Exact pixel-byte and capacity calculations
- 2,000 characters packing to 1,750 bytes
- Round-trips for 1 character, the demo sentence, punctuation and 2,000
  characters
- Wrong-passphrase rejection
- Clean-image rejection
- Same file size and header after embedding
- Maximum pixel-byte change of 1
- Coprime stride and non-repeating positions
- Over-capacity rejection without modifying the input
- Width, bit-depth and compression rejection

### Python reference

```bash
python3 verification/ghostpixel_reference.py
```

The Python implementation independently reproduces the frame, packing,
checksum, hash, cipher and stride rules. It generates sample BMP files under
`verification/generated/` and writes `verification/test_results.txt`.

### Continuous integration

GitHub Actions runs both suites on every push and pull request. It also checks
that the Assembly source, live page and core documentation are present.

## Reference test vector

Clean image:

- 128 × 128
- 24-bit BMP
- 49,206 bytes
- Pixel offset 54
- 49,152 pixel bytes
- 6,144 frame-byte capacity
- 7,012 theoretical characters
- 2,000 usable characters

Demo message:

```text
GhostPixel hides this message inside the pixels.
```

Demo passphrase:

```text
GhostPixelDemo
```

Expected derived values:

```text
Message length: 47 characters
Packed payload: 42 bytes
Frame:          50 bytes
Frame bits:     400
Start:          48,369
Stride:         1,883
GCD:            1
Changed bytes:  196 of 400 touched bytes
Maximum change: 1
```

## Manual Assembly test plan

Build with the Win32/x86 platform and Irvine32 linked.

| Test | Steps | Expected result |
|---|---|---|
| Header inspector | Option 3, load `sample_input.bmp` | BM, 128 × 128, 24-bit, offset 54, capacity 7,012 theoretical / 2,000 usable |
| Embed | Option 1, clean sample, message, passphrase | Capacity check passes, dashboard progress reaches 100%, output is saved |
| Memory comparison | Option 4 after embedding | DumpMem shows before/after target bytes and 32 hidden bits |
| Extract | Option 2, `ghostpixel_output.bmp`, same passphrase | Exact original message is displayed |
| Wrong passphrase | Option 2, stego image, different passphrase | Clear wrong-passphrase/no-message error |
| Clean image | Option 2, clean sample | Clear no-message error |
| Over capacity | Small valid BMP with a long message | Needed and available bytes shown; nothing embedded or written |
| Unsupported width | BMP width not divisible by 4 | Width error |
| Unsupported depth | 32-bit BMP | 24-bit-only error |
| Compressed BMP | Compression field non-zero | Compression error |
| Output as input | Try embedding into `ghostpixel_output.bmp` | Rename-input error; original output is not overwritten as its own input |
| Maximum message | 2,000 printable ASCII characters in 128 × 128 sample | Embeds and extracts exactly |

## Cross-implementation check

1. Embed a message in the live browser workspace and download the BMP.
2. Extract that BMP in the Assembly program with the same passphrase.
3. Embed a different message in Assembly.
4. Extract `ghostpixel_output.bmp` in the browser workspace.

Both directions should recover the exact text. This checks the complete
compatibility contract rather than only one implementation against itself.

## Known test boundary

Automated tests verify the algorithm and browser implementation. They do not
replace assembling and linking `src/GhostPixel.asm` with the exact Irvine32
package used in the lab. That final Windows build check remains part of the
manual test plan.
