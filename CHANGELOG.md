# Changelog

All notable changes to GhostPixel are documented here.

## [1.2.0] - 2026-12-17

### Changed

- Replaced the generic GP mark with a custom pixel-ghost logo and favicon.
- Refined the 3D interface into a quieter crafted identity: layered BMP pixel
  planes, editorial typography, restrained glass, realistic shadows and less
  neon decoration across cards and controls.

## [1.1.0] - 2026-12-17

### Changed

- Rebuilt the live workspace as a fully dynamic realistic 3D experience.
- Added a real-time projected pixel-vault scene with depth, lighting, particles,
  perspective grid, pointer parallax and operation-reactive energy states.
- Added a rotating six-face GhostPixel vault, orbital rings and floating
  technical chips to the hero.
- Added realistic glass materials, bevelled controls, dynamic glare, card tilt,
  depth shadows and scroll-reveal motion across the workspace.
- Preserved the complete embed, extract, inspector, telemetry, log and hex
  monitor workflow with reduced-motion support.

## [1.0.0] - 2026-12-17

### Added

- Complete x86 MASM/Irvine32 GhostPixel program.
- Packed BMP header `STRUCT` and strict 24-bit BMP validation.
- Four-panel green-on-black console dashboard.
- Operations, telemetry, bit-manipulation log and live hex monitor.
- Progress bar and DumpMem before/after memory comparison.
- Hidden passphrase input with DJB2 hashing and RAM wiping.
- Seven-bit ASCII packing.
- `GHPX` frame with length and checksum validation.
- LCG-derived XOR/ROL encryption and ROR/XOR decryption.
- Passphrase-derived coprime-stride LSB embedding and extraction.
- Capacity checking before embedding or writing.
- Safe fixed-name output to `ghostpixel_output.bmp`.
- Live GitHub Pages workspace with local file processing.
- Clean sample and demo stego generation.
- Capacity calculator and interactive header inspector.
- JavaScript and Python verification suites.
- Architecture, algorithm, proposal and testing documentation.
- GitHub Actions continuous integration.

### Security notes

- Wrong passphrases and clean images fail closed.
- Passphrases are never written into output BMPs.
- The XOR/ROL cipher is educational and is not presented as production-grade
  encryption.
