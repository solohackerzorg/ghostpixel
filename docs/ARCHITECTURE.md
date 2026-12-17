# GhostPixel Architecture

GhostPixel has one algorithm and two complete front ends:

1. The original x86 MASM/Irvine32 console program.
2. A browser workspace published through GitHub Pages.

Both use the same BMP validation rules, frame layout, packing, checksum, hash,
cipher and stride derivation. A stego BMP produced by one implementation can be
extracted by the other when the same passphrase is supplied.

## System view

```text
                         ┌──────────────────────────┐
 BMP file ──────────────▶│ Header validation        │
                         │ signature, format, bounds│
                         └────────────┬─────────────┘
                                      │
 Message ──▶ 7-bit packing ──▶ frame ─┤
                                      ▼
 Passphrase ─▶ DJB2 hash ──▶ XOR/ROL encryption
                                      │
                                      ▼
                         Coprime-stride LSB embedding
                                      │
                                      ▼
                              Stego BMP output

 Stego BMP ─▶ stride extraction ─▶ header decrypt/validate
                                      │
                                      ▼
                         payload decrypt ─▶ checksum
                                      │
                                      ▼
                              7-bit unpacking
```

## Assembly program

`src/GhostPixel.asm` is organized into focused procedures:

| Area | Main procedures | Responsibility |
|---|---|---|
| Dashboard | `DrawDashboard`, `DrawBox`, `DrawProgressBar`, `UpdateHexMonitor` | Four panels, telemetry, log, progress and live byte monitor |
| File and BMP | `LoadBMPFile`, `ValidateBMP`, `DisplayBMPHeader`, `SaveOutputFile` | RAM loading, packed `STRUCT` validation and safe output |
| Input | `ReadMessageCustom`, `ReadPassphraseHidden` | Printable ASCII message input and hidden passphrase echo |
| Packing | `PackMessage`, `UnpackMessage` | Seven-bit stream conversion |
| Frame | `ChecksumData`, `BuildFrame`, `ComputeFrameLengths` | Signature, length, checksum and capacity arithmetic |
| Cipher | `HashPassphraseAndWipe`, `NextKeyByte`, `EncryptBytes`, `DecryptBytes` | DJB2, LCG key stream and XOR/ROL |
| Embedding | `DeriveStrideAndStart`, `EmbedFrameBits`, `ExtractBits` | Coprime positions and LSB read/write |
| Operations | `EmbedOperation`, `ExtractOperation`, `InspectOperation`, `MemoryComparison`, `HelpOperation` | Menu workflows and error handling |

The image, message, packed payload, frame and passphrase each have dedicated
RAM buffers. Registers hold only the current pointer, byte, bit, counter or
intermediate arithmetic value. Procedures use `USES` where register
preservation matters.

### Memory model

| Buffer | Size | Purpose |
|---|---:|---|
| `imageBuffer` | 399,360 bytes | Complete BMP file, maximum 390 KiB |
| `messageBuffer` | 2,001 bytes | ASCII message plus null terminator |
| `packedBuffer` | 1,750 bytes | Maximum 7-bit packed payload |
| `frameBuffer` | 1,758 bytes | Header plus packed payload |
| `passBuffer` | 65 bytes | Temporary passphrase input, wiped after hashing |
| Snapshot buffers | 32 bytes each | Before, after and hidden-bit DumpMem evidence |

### Dashboard layout

The Assembly dashboard targets an 80 × 25 console:

```text
┌──────────────────────┬──────────────────────┐
│ Operations           │ Telemetry            │
├──────────────────────┼──────────────────────┤
│ Bit-manipulation log │ Hex memory monitor   │
└──────────────────────┴──────────────────────┘
Progress [################--------------] 50%
Select an operation [0-5]:
```

Input forms temporarily replace the dashboard so long filenames, messages and
hidden passphrases have a clean screen. Embedding and extraction redraw the
dashboard and update progress and hex data live.

## Browser workspace

The live page is intentionally dependency-free:

| File | Responsibility |
|---|---|
| `index.html` | Semantic page structure and workspace controls |
| `assets/css/styles.css` | Responsive dark-green interface |
| `assets/js/ghostpixel-core.js` | Pure, testable algorithm implementation |
| `assets/js/app.js` | File handling, previews, telemetry, progress, log and downloads |

The browser core accepts and returns `Uint8Array` data. It does not send files,
messages or passphrases to a server. Object URLs are used only for local BMP
previews and downloads.

Embedding and extraction periodically yield to the browser event loop so the
progress bar and hex monitor can update during long frames.

## Compatibility contract

The implementations agree on these details:

- Little-endian BMP and frame fields
- `GHPX` signature bytes `47 48 50 58`
- Message length as a little-endian `WORD`
- Fletcher-style checksum modulo 255
- Seven-bit packing, least-significant bit first
- DJB2 initial value 5381 and multiplier 33
- Cipher state initialized with `hash XOR 9E3779B9h`
- LCG multiplier 1,664,525 and increment 1,013,904,223
- Rotate count `(byteIndex MOD 7) + 1`
- Start position `hash MOD pixelBytes`
- Initial stride candidate from the upper hash bits, adjusted to be coprime
- Frame bits embedded least-significant bit first

Changing any one of these details creates a different format version and would
break cross-implementation extraction.

## Error handling

Errors are explicit and fail closed:

- Unsupported or malformed BMPs are rejected before embedding.
- Over-capacity messages are rejected before pixels or output files change.
- The fixed output filename cannot be used as the embedding input in Assembly.
- Wrong passphrases and clean images produce a signature error.
- Invalid lengths, checksum failures and non-printable recovered text are
  rejected instead of displayed.
- Passphrase input is wiped after hashing; cipher state is wiped after an
  operation or failure.

## Security boundary

GhostPixel demonstrates steganography and bitwise cipher construction. It does
not provide production confidentiality or undetectability. See
[`SECURITY.md`](../SECURITY.md) for the full boundary.
