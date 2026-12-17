# GhostPixel Project Proposal

## Low-Level Steganography & Cryptographic Vault

x86 MASM and Irvine32 · CS226L

## 1. Abstract and Motivation

Embedded security modules and firmware protectors rely on fast bitwise
operations to conceal sensitive data with minimal overhead. GhostPixel is a
32-bit x86 Assembly application that combines lightweight symmetric encryption
with Least Significant Bit (LSB) image steganography. A user-entered ASCII
message is packed, encrypted in memory, and hidden inside the pixel bytes of an
uncompressed 24-bit BMP image. On request, the hidden bits are extracted and
decrypted to recover the original message. The project is presented through an
interactive four-panel console dashboard built entirely with Irvine32.

## 2. Project Objectives

- Parse BMP structures with a packed MASM `STRUCT` and verify the `BM`
  signature (`4D42h`), dimensions, 24-bit format, compression field and pixel
  offset.
- Pack each ASCII character into seven bits, reducing the payload by 12.5%
  before encryption.
- Derive a key stream from a hidden passphrase using a DJB2 hash, then apply
  XOR and ROL/ROR rotations.
- Embed ciphertext bits at passphrase-derived stride positions using
  `AND 0FEh` / `OR` masks and extract them through bit isolation and shifts.
- Check capacity before embedding and verify the `GHPX` signature, length
  field and checksum during extraction.
- Build a pure-MASM green-on-black dashboard using `Gotoxy`, `SetTextColor`,
  `ReadKey`, a progress bar, a live hex monitor and `DumpMem`.

## 3. Technical Feasibility

Pixel data and message bytes remain in RAM buffers. Registers act only as a
sliding window: ESI and EDI as pointers, AL/BL/DL for the current byte or bit,
and ECX/EDX for counters and division. Procedures preserve state with `USES`
and the runtime stack.

A 24-bit BMP is uncompressed, so no decompression or colour conversion is
required. Bytes after the header are raw colour values from 0 to 255. Changing
bit 0 alters a value by at most ±1, which is visually negligible. Requiring the
width to be a multiple of four removes BMP row-padding complications because
each row then contains a multiple of 12 bytes.

One bit can be stored in each pixel byte:

```text
capacityBytes = floor(width * height * 3 / 8)
```

A 128 × 128 image provides 6,144 frame bytes. After the 8-byte frame header,
7-bit packing raises theoretical text capacity from about 6,136 to 7,012
characters. The project nevertheless limits messages to 2,000 characters.
Embedding is a short loop of integer and bitwise operations and uses no
floating-point arithmetic.

## 4. Proposed System Pipeline

| Stage | Operation | Main Irvine32 / x86 elements |
|---|---|---|
| File stream | Load the complete BMP into a RAM buffer | `OpenInputFile`, `ReadFromFile` |
| BMP inspection | Validate signature, dimensions, bit depth, compression and pixel offset | Packed `STRUCT`, `CMP`, `TEST` |
| Packing | Convert ASCII characters to a 7-bit stream | `SHL`, `SHR`, `OR`, accumulator register |
| Cipher pass | Encrypt the complete frame with a passphrase-derived key stream | DJB2, `XOR`, `ROL`/`ROR` |
| LSB injection | Scatter frame bits through pixel bytes at a coprime stride | `AND 0FEh`, `OR`, modulo position update |
| Save and verify | Write a new BMP and compare target bytes before and after | `CreateOutputFile`, `WriteToFile`, `DumpMem` |

The encrypted frame contains a 4-byte `GHPX` signature, a 2-byte
original-length field, a 2-byte checksum and the packed message. The complete
frame, including the signature, is encrypted. Extraction therefore detects a
wrong passphrase or a clean image instead of displaying garbage text.

## 5. Scope

### In scope

- Uncompressed 24-bit BMP only; width multiple of four; file under about
  390 KB.
- ASCII text messages from 1 to 2,000 characters.
- BMP header parsing and validation with a MASM `STRUCT`.
- 7-bit packing, passphrase-based XOR + ROL encryption and hidden passphrase
  entry.
- LSB embedding and extraction at passphrase-derived stride positions.
- Capacity checking before embedding, with needed and available bytes shown.
- Four-panel console dashboard and saving to a new output file so the original
  remains untouched.

### Out of scope

- JPEG, PNG and other BMP formats.
- Strong encryption such as AES or RSA.
- Hiding files or images.
- A GUI with mouse or windows.
- Resistance to steganalysis tools.
- Splitting a message across several images.

The XOR/rotate cipher is educational and demonstrates low-level bitwise
operations; it is not production-grade encryption.

## 6. Alignment with CS226L Lab Syllabus

Only IA-32 MASM, Visual Studio and the standard Irvine32 package are used, with
no third-party libraries and no floating-point arithmetic. The project
exercises data definitions and structures, file input/output, conditional and
loop control, stack-based procedure discipline, shifts and rotations, logical
masks, integer division and modulo reasoning, console positioning and colour,
and memory inspection with `DumpMem`.

## 7. Console User Interface

- **Operations Panel:** Encrypt and Hide, Extract and Decrypt, BMP Header
  Inspector, Memory Comparison, Help and Exit.
- **Telemetry Panel:** filename, file size, dimensions, pixel offset, pixel
  bytes, usable capacity, message/frame size, start position, stride and an
  ASCII progress bar.
- **Bit-Manipulation Log:** validation, embedding, extraction and error
  messages.
- **Hex Memory Monitor:** live bit index, pixel position, before/after byte
  values and hidden bit; `DumpMem` provides the fuller before/after
  comparison.

## 8. Success Criteria and Test Plan

| Test | Expected result |
|---|---|
| Inspect a valid 128 × 128 BMP | Correct BM signature, dimensions, offset, pixel bytes and capacity |
| Hide and extract a message | Recovered text is identical to the original |
| Compare input and output images | Same size and header; changed pixel bytes differ by at most ±1 |
| Extract with a wrong passphrase | Clear error instead of garbage text |
| Extract from a clean image | Clear no-message error |
| Use a message too long for a small image | Rejected before embedding or writing, with capacity shown |
| Try unsupported images | Non-BMP, compressed, non-24-bit and unsuitable-width images rejected |

## 9. Expected Output

The completed project reads a BMP image and verifies its BM signature,
dimensions and format. A secret ASCII message is packed, encrypted using XOR
and rotate operations, and hidden in scattered pixel LSBs. The resulting stego
image looks visually identical to the original, while the full message can be
extracted without loss using the correct passphrase. All functions are combined
into one Visual Studio MASM project with a four-panel Irvine32 dashboard,
progress reporting, a bit-manipulation log, a live hex monitor and DumpMem
memory comparison.
