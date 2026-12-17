# Security Notes

GhostPixel is an educational steganography and bitwise-cipher project. It is
designed for a computer-organization lab and transparent demonstration, not for
protecting sensitive production data.

## What GhostPixel does

- Validates BMP structure and bounds before processing.
- Checks message capacity before embedding.
- Keeps the passphrase out of the output BMP.
- Wipes the Assembly passphrase buffer after hashing.
- Encrypts the complete frame, including its signature.
- Validates signature, length, capacity, checksum and printable ASCII during
  extraction.
- Processes browser files locally without uploading them.

## What GhostPixel does not guarantee

- The XOR/ROL cipher is not a replacement for AES, ChaCha20 or authenticated
  encryption.
- DJB2 is a fast hash, not a password-based key-derivation function.
- LSB steganography may be detected by statistical or specialist steganalysis.
- A weak passphrase remains weak even though it is hidden during typing.
- Anyone who knows the algorithm and passphrase can extract the message.

Use a standard authenticated-encryption tool for real secrets.

## Reporting an issue

Open a GitHub issue for reproducible defects in BMP validation, round-trip
behaviour, capacity handling or documentation. Do not include private messages,
passphrases or personal images in a public issue.
