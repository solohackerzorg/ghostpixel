/**
 * GhostPixel core algorithm.
 *
 * This browser implementation is byte-for-byte compatible with
 * src/GhostPixel.asm: same frame, 7-bit packing, checksum, DJB2 hash,
 * LCG key stream, XOR/ROL cipher and coprime-stride LSB positions.
 */

export const MAX_FILE_SIZE = 399_360;
export const MAX_MESSAGE = 2_000;
export const MAX_PASSPHRASE = 64;
export const FRAME_HEADER = 8;
export const DEMO_MESSAGE = 'GhostPixel hides this message inside the pixels.';
export const DEMO_PASSPHRASE = 'GhostPixelDemo';

const MASK32 = 0xffffffff;

export class GhostPixelError extends Error {
  constructor(code, message) {
    super(message);
    this.name = 'GhostPixelError';
    this.code = code;
  }
}

function fail(code, message) {
  throw new GhostPixelError(code, message);
}

function asBytes(input) {
  if (input instanceof Uint8Array) return input;
  if (input instanceof ArrayBuffer) return new Uint8Array(input);
  if (ArrayBuffer.isView(input)) {
    return new Uint8Array(input.buffer, input.byteOffset, input.byteLength);
  }
  fail('INVALID_INPUT', 'Expected BMP bytes.');
}

export function djb2(passphrase) {
  validatePassphrase(passphrase);
  let hash = 5381;
  for (let index = 0; index < passphrase.length; index += 1) {
    hash = (Math.imul(hash, 33) + passphrase.charCodeAt(index)) >>> 0;
  }
  return hash >>> 0;
}

export function validatePassphrase(passphrase) {
  if (typeof passphrase !== 'string' || passphrase.length === 0) {
    fail('EMPTY_PASSPHRASE', 'Passphrase cannot be empty.');
  }
  if (passphrase.length > MAX_PASSPHRASE) {
    fail('PASSPHRASE_TOO_LONG', `Passphrase must be at most ${MAX_PASSPHRASE} characters.`);
  }
  for (let index = 0; index < passphrase.length; index += 1) {
    const code = passphrase.charCodeAt(index);
    if (code < 32 || code > 126) {
      fail('INVALID_PASSPHRASE', 'Passphrase must use printable ASCII characters.');
    }
  }
}

export function validateMessage(message) {
  if (typeof message !== 'string' || message.length === 0) {
    fail('EMPTY_MESSAGE', 'Message cannot be empty.');
  }
  if (message.length > MAX_MESSAGE) {
    fail('MESSAGE_TOO_LONG', `Message must be at most ${MAX_MESSAGE} characters.`);
  }
  for (let index = 0; index < message.length; index += 1) {
    const code = message.charCodeAt(index);
    if (code < 32 || code > 126) {
      fail('INVALID_MESSAGE', 'Message must use printable ASCII characters.');
    }
  }
}

export function pack7Bit(message) {
  validateMessage(message);
  const output = [];
  let accumulator = 0;
  let validBits = 0;

  for (let index = 0; index < message.length; index += 1) {
    accumulator |= message.charCodeAt(index) << validBits;
    validBits += 7;
    while (validBits >= 8) {
      output.push(accumulator & 0xff);
      accumulator >>>= 8;
      validBits -= 8;
    }
  }
  if (validBits > 0) output.push(accumulator & 0xff);
  return Uint8Array.from(output);
}

export function unpack7Bit(packed, length) {
  const bytes = asBytes(packed);
  let accumulator = 0;
  let validBits = 0;
  let byteIndex = 0;
  let output = '';

  while (output.length < length) {
    while (validBits < 7) {
      if (byteIndex >= bytes.length) {
        fail('TRUNCATED_FRAME', 'Hidden frame ended before the message was complete.');
      }
      accumulator |= bytes[byteIndex] << validBits;
      byteIndex += 1;
      validBits += 8;
    }
    const code = accumulator & 0x7f;
    if (code < 32 || code > 126) {
      fail('INVALID_TEXT', 'Recovered data is not printable ASCII text.');
    }
    output += String.fromCharCode(code);
    accumulator >>>= 7;
    validBits -= 7;
  }
  return output;
}

export function checksum(data) {
  const bytes = asBytes(data);
  let sum1 = 0;
  let sum2 = 0;
  for (const byte of bytes) {
    sum1 = (sum1 + byte) % 255;
    sum2 = (sum2 + sum1) % 255;
  }
  return (sum2 << 8) | sum1;
}

function rol8(value, count) {
  return ((value << count) | (value >>> (8 - count))) & 0xff;
}

function ror8(value, count) {
  return ((value >>> count) | (value << (8 - count))) & 0xff;
}

export class GhostPixelCipher {
  constructor(passphrase) {
    this.state = (djb2(passphrase) ^ 0x9e3779b9) >>> 0;
    if (this.state === 0) this.state = 0xa5a5a5a5;
    this.index = 0;
  }

  nextKeyByte() {
    this.state = (Math.imul(this.state, 1_664_525) + 1_013_904_223) >>> 0;
    return this.state >>> 24;
  }

  encrypt(data) {
    const bytes = asBytes(data);
    const output = new Uint8Array(bytes.length);
    for (let index = 0; index < bytes.length; index += 1) {
      const mixed = bytes[index] ^ this.nextKeyByte();
      output[index] = rol8(mixed, (this.index % 7) + 1);
      this.index += 1;
    }
    return output;
  }

  decrypt(data) {
    const bytes = asBytes(data);
    const output = new Uint8Array(bytes.length);
    for (let index = 0; index < bytes.length; index += 1) {
      const unrotated = ror8(bytes[index], (this.index % 7) + 1);
      output[index] = unrotated ^ this.nextKeyByte();
      this.index += 1;
    }
    return output;
  }
}

function gcd(a, b) {
  let left = a;
  let right = b;
  while (right !== 0) {
    const remainder = left % right;
    left = right;
    right = remainder;
  }
  return left;
}

export function derivePositions(passphrase, pixelBytes) {
  if (!Number.isInteger(pixelBytes) || pixelBytes <= 1) {
    fail('IMAGE_TOO_SMALL', 'Image has too few pixel bytes.');
  }
  const hash = djb2(passphrase);
  const start = hash % pixelBytes;
  let stride = ((hash >>> 16) % (pixelBytes - 1)) + 1;
  while (gcd(stride, pixelBytes) !== 1) {
    stride += 1;
    if (stride >= pixelBytes) stride = 1;
  }
  return { hash, start, stride, gcd: gcd(stride, pixelBytes) };
}

export function capacityForDimensions(width, height) {
  const pixelBytes = width * Math.abs(height) * 3;
  const capacityBytes = Math.floor(pixelBytes / 8);
  const capacityChars = capacityBytes > FRAME_HEADER
    ? Math.floor(((capacityBytes - FRAME_HEADER) * 8) / 7)
    : 0;
  return {
    pixelBytes,
    capacityBytes,
    capacityChars,
    usableChars: Math.min(capacityChars, MAX_MESSAGE),
  };
}

export function frameSizeForMessage(messageLength) {
  const packedBytes = Math.ceil((messageLength * 7) / 8);
  const frameBytes = FRAME_HEADER + packedBytes;
  return { packedBytes, frameBytes, frameBits: frameBytes * 8 };
}

export function parseBMP(input) {
  const bytes = asBytes(input);
  if (bytes.length > MAX_FILE_SIZE) {
    fail('FILE_TOO_LARGE', 'File is larger than the 390 KiB project limit.');
  }
  if (bytes.length < 54) {
    fail('FILE_TOO_SMALL', 'File is too small to contain a complete BMP header.');
  }

  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const signature = String.fromCharCode(bytes[0], bytes[1]);
  const headerFileSize = view.getUint32(2, true);
  const pixelOffset = view.getUint32(10, true);
  const dibHeaderSize = view.getUint32(14, true);
  const width = view.getInt32(18, true);
  const height = view.getInt32(22, true);
  const planes = view.getUint16(26, true);
  const bitsPerPixel = view.getUint16(28, true);
  const compression = view.getUint32(30, true);
  const imageSizeField = view.getUint32(34, true);

  if (signature !== 'BM') {
    fail('BAD_SIGNATURE', 'Invalid BMP: the BM signature (4D42h) was not found.');
  }
  if (headerFileSize !== bytes.length) {
    fail('BAD_FILE_SIZE', 'Invalid BMP: header file-size field does not match the file.');
  }
  if (dibHeaderSize < 40) {
    fail('BAD_DIB_SIZE', 'Unsupported BMP: DIB header is smaller than 40 bytes.');
  }
  if (planes !== 1) {
    fail('BAD_PLANES', 'Unsupported BMP: colour planes must be 1.');
  }
  if (bitsPerPixel !== 24) {
    fail('BAD_BIT_DEPTH', 'Unsupported BMP: only 24-bit BMP images are accepted.');
  }
  if (compression !== 0) {
    fail('COMPRESSED_BMP', 'Unsupported BMP: compressed BMP data is not accepted.');
  }
  if (width <= 0 || width % 4 !== 0) {
    fail('BAD_WIDTH', 'Unsupported BMP: width must be positive and a multiple of 4.');
  }
  if (height === 0) {
    fail('BAD_HEIGHT', 'Unsupported BMP: height cannot be zero.');
  }
  if (pixelOffset < 54 || pixelOffset >= bytes.length) {
    fail('BAD_OFFSET', 'Invalid BMP: pixel-data offset is outside the file.');
  }

  const capacity = capacityForDimensions(width, height);
  if (pixelOffset + capacity.pixelBytes > bytes.length) {
    fail('PIXEL_DATA_OVERFLOW', 'Invalid BMP: pixel data extends beyond the end of the file.');
  }

  return {
    signature,
    signatureHex: '4D42h',
    fileBytes: bytes.length,
    headerFileSize,
    dibHeaderSize,
    width,
    height,
    absHeight: Math.abs(height),
    topDown: height < 0,
    planes,
    bitsPerPixel,
    compression,
    imageSizeField,
    pixelOffset,
    rowBytes: width * 3,
    rowPaddingBytes: 0,
    ...capacity,
  };
}

export function buildFrame(message) {
  const packed = pack7Bit(message);
  const frame = new Uint8Array(FRAME_HEADER + packed.length);
  frame.set([0x47, 0x48, 0x50, 0x58], 0); // GHPX
  const view = new DataView(frame.buffer);
  view.setUint16(4, message.length, true);
  view.setUint16(6, checksum(packed), true);
  frame.set(packed, FRAME_HEADER);
  return { frame, packed, checksum: checksum(packed) };
}

function snapshotEntry(position, before, after, bit) {
  return { position, before, after, bit };
}

async function maybeYield(progress, onProgress) {
  if (onProgress) onProgress(progress);
  if (progress.bitIndex % 1024 === 0 || progress.bitIndex === progress.totalBits) {
    await new Promise((resolve) => setTimeout(resolve, 0));
  }
}

export async function embedBMP(input, message, passphrase, options = {}) {
  const bytes = asBytes(input);
  const info = parseBMP(bytes);
  validateMessage(message);
  validatePassphrase(passphrase);

  const { frame, packed, checksum: frameChecksum } = buildFrame(message);
  if (frame.length > info.capacityBytes) {
    fail(
      'CAPACITY_EXCEEDED',
      `Message is too long for this image. Frame needs ${frame.length} bytes; ` +
      `image capacity is ${info.capacityBytes} bytes. Nothing was embedded.`,
    );
  }

  const encryptedFrame = new GhostPixelCipher(passphrase).encrypt(frame);
  const derived = derivePositions(passphrase, info.pixelBytes);
  const output = new Uint8Array(bytes);
  const snapshot = [];
  const totalBits = encryptedFrame.length * 8;
  let current = derived.start;
  let changedBytes = 0;
  let maxByteChange = 0;

  for (let bitIndex = 0; bitIndex < totalBits; bitIndex += 1) {
    const bit = (encryptedFrame[bitIndex >> 3] >> (bitIndex & 7)) & 1;
    const target = info.pixelOffset + current;
    const before = output[target];
    const after = (before & 0xfe) | bit;
    output[target] = after;

    if (after !== before) changedBytes += 1;
    maxByteChange = Math.max(maxByteChange, Math.abs(after - before));
    if (snapshot.length < 32) {
      snapshot.push(snapshotEntry(current, before, after, bit));
    }

    current += derived.stride;
    if (current >= info.pixelBytes) current -= info.pixelBytes;

    if (options.onProgress && (bitIndex % 128 === 0 || bitIndex + 1 === totalBits)) {
      await maybeYield({
        phase: 'embedding',
        bitIndex: bitIndex + 1,
        totalBits,
        percent: Math.round(((bitIndex + 1) / totalBits) * 100),
        position: current,
        before,
        after,
        bit,
      }, options.onProgress);
    }
  }

  return {
    output,
    info,
    messageLength: message.length,
    packedBytes: packed.length,
    frameBytes: frame.length,
    frameBits: totalBits,
    checksum: frameChecksum,
    start: derived.start,
    stride: derived.stride,
    gcd: derived.gcd,
    changedBytes,
    touchedBytes: totalBits,
    maxByteChange,
    capacityUsedPercent: (totalBits / info.pixelBytes) * 100,
    snapshot,
  };
}

export async function extractBMP(input, passphrase, options = {}) {
  const bytes = asBytes(input);
  const info = parseBMP(bytes);
  validatePassphrase(passphrase);

  const derived = derivePositions(passphrase, info.pixelBytes);
  const cipher = new GhostPixelCipher(passphrase);
  const snapshot = [];
  let current = derived.start;
  let touchedBits = 0;
  let progressTotalBits = FRAME_HEADER * 8;

  async function takeBytes(count) {
    const output = new Uint8Array(count);
    for (let bitIndex = 0; bitIndex < count * 8; bitIndex += 1) {
      const target = info.pixelOffset + current;
      const pixelByte = bytes[target];
      const bit = pixelByte & 1;
      if (bit) output[bitIndex >> 3] |= 1 << (bitIndex & 7);

      if (snapshot.length < 32) {
        snapshot.push(snapshotEntry(current, pixelByte, pixelByte, bit));
      }

      const completedPosition = current;
      current += derived.stride;
      if (current >= info.pixelBytes) current -= info.pixelBytes;
      touchedBits += 1;

      if (options.onProgress && (touchedBits % 128 === 0 || bitIndex + 1 === count * 8)) {
        await maybeYield({
          phase: 'extracting',
          bitIndex: touchedBits,
          totalBits: progressTotalBits,
          percent: Math.min(100, Math.round((touchedBits / progressTotalBits) * 100)),
          position: completedPosition,
          before: pixelByte,
          after: pixelByte,
          bit,
        }, options.onProgress);
      }
    }
    return output;
  }

  const header = cipher.decrypt(await takeBytes(FRAME_HEADER));
  const signature = String.fromCharCode(...header.slice(0, 4));
  if (signature !== 'GHPX') {
    fail('NO_MESSAGE', 'Wrong passphrase, or this image contains no GhostPixel message.');
  }

  const headerView = new DataView(header.buffer, header.byteOffset, header.byteLength);
  const messageLength = headerView.getUint16(4, true);
  const expectedChecksum = headerView.getUint16(6, true);
  if (messageLength < 1 || messageLength > MAX_MESSAGE) {
    fail('BAD_LENGTH', 'Wrong passphrase, or the hidden length field is invalid.');
  }

  const sizes = frameSizeForMessage(messageLength);
  if (sizes.frameBytes > info.capacityBytes) {
    fail('BAD_LENGTH', 'Wrong passphrase, or the hidden frame exceeds image capacity.');
  }
  progressTotalBits = sizes.frameBits;

  const packed = cipher.decrypt(await takeBytes(sizes.packedBytes));
  const actualChecksum = checksum(packed);
  if (actualChecksum !== expectedChecksum) {
    fail('BAD_CHECKSUM', 'Hidden data failed its checksum. Wrong passphrase or damaged image.');
  }

  return {
    message: unpack7Bit(packed, messageLength),
    info,
    messageLength,
    packedBytes: sizes.packedBytes,
    frameBytes: sizes.frameBytes,
    frameBits: sizes.frameBits,
    checksum: expectedChecksum,
    start: derived.start,
    stride: derived.stride,
    gcd: derived.gcd,
    touchedBytes: touchedBits,
    snapshot,
  };
}

export function generateSampleBMP(width = 128, height = 128) {
  if (!Number.isInteger(width) || width <= 0 || width % 4 !== 0) {
    fail('BAD_WIDTH', 'Sample width must be positive and a multiple of 4.');
  }
  if (!Number.isInteger(height) || height === 0) {
    fail('BAD_HEIGHT', 'Sample height cannot be zero.');
  }
  const absHeight = Math.abs(height);
  const pixelBytes = width * absHeight * 3;
  const fileSize = 54 + pixelBytes;
  if (fileSize > MAX_FILE_SIZE) {
    fail('FILE_TOO_LARGE', 'Sample image exceeds the 390 KiB project limit.');
  }

  const bytes = new Uint8Array(fileSize);
  const view = new DataView(bytes.buffer);
  bytes[0] = 0x42; // B
  bytes[1] = 0x4d; // M
  view.setUint32(2, fileSize, true);
  view.setUint32(10, 54, true);
  view.setUint32(14, 40, true);
  view.setInt32(18, width, true);
  view.setInt32(22, height, true);
  view.setUint16(26, 1, true);
  view.setUint16(28, 24, true);
  view.setUint32(30, 0, true);
  view.setUint32(34, pixelBytes, true);
  view.setInt32(38, 2835, true);
  view.setInt32(42, 2835, true);

  let offset = 54;
  for (let fileRow = 0; fileRow < absHeight; fileRow += 1) {
    const y = height > 0 ? absHeight - 1 - fileRow : fileRow;
    for (let x = 0; x < width; x += 1) {
      const red = Math.round((x * 255) / Math.max(width - 1, 1));
      const green = Math.round((y * 255) / Math.max(absHeight - 1, 1));
      const blue = Math.round(((x + y) * 255) / Math.max(width + absHeight - 2, 1));
      bytes[offset] = blue;
      bytes[offset + 1] = green;
      bytes[offset + 2] = red;
      offset += 3;
    }
  }
  return bytes;
}

export async function generateDemoStego() {
  return embedBMP(generateSampleBMP(), DEMO_MESSAGE, DEMO_PASSPHRASE);
}
