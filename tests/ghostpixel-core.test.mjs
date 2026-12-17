import assert from 'node:assert/strict';
import test from 'node:test';

import {
  DEMO_MESSAGE,
  DEMO_PASSPHRASE,
  capacityForDimensions,
  derivePositions,
  embedBMP,
  extractBMP,
  frameSizeForMessage,
  generateSampleBMP,
  pack7Bit,
  parseBMP,
} from '../assets/js/ghostpixel-core.js';

test('128x128 header and capacity match the Assembly design', () => {
  const info = parseBMP(generateSampleBMP());
  assert.equal(info.signature, 'BM');
  assert.equal(info.width, 128);
  assert.equal(info.height, 128);
  assert.equal(info.pixelOffset, 54);
  assert.equal(info.pixelBytes, 49_152);
  assert.equal(info.capacityBytes, 6_144);
  assert.equal(info.capacityChars, 7_012);
  assert.equal(info.usableChars, 2_000);
});

test('7-bit packing reduces 2000 characters to 1750 bytes', () => {
  const message = 'GhostPixel-2000 '.repeat(125).slice(0, 2_000);
  assert.equal(message.length, 2_000);
  assert.equal(pack7Bit(message).length, 1_750);
  assert.deepEqual(frameSizeForMessage(2_000), {
    packedBytes: 1_750,
    frameBytes: 1_758,
    frameBits: 14_064,
  });
});

test('round-trip recovers short, punctuation and maximum-length messages', async () => {
  const sample = generateSampleBMP();
  const messages = [
    'A',
    DEMO_MESSAGE,
    'Punctuation! Numbers 12345, symbols #@$% and spaces.',
    'GhostPixel-2000 '.repeat(125).slice(0, 2_000),
  ];

  for (const message of messages) {
    const embedded = await embedBMP(sample, message, DEMO_PASSPHRASE);
    const extracted = await extractBMP(embedded.output, DEMO_PASSPHRASE);
    assert.equal(extracted.message, message);
    assert.equal(embedded.maxByteChange <= 1, true);
  }
});

test('wrong passphrase and clean image fail closed', async () => {
  const sample = generateSampleBMP();
  const embedded = await embedBMP(sample, DEMO_MESSAGE, DEMO_PASSPHRASE);

  await assert.rejects(
    extractBMP(embedded.output, 'WrongPassphrase'),
    /Wrong passphrase|no GhostPixel message/,
  );
  await assert.rejects(
    extractBMP(sample, DEMO_PASSPHRASE),
    /Wrong passphrase|no GhostPixel message/,
  );
});

test('embedding preserves size and header and changes bytes by at most one', async () => {
  const sample = generateSampleBMP();
  const embedded = await embedBMP(sample, DEMO_MESSAGE, DEMO_PASSPHRASE);

  assert.equal(embedded.output.length, sample.length);
  assert.deepEqual(embedded.output.slice(0, 54), sample.slice(0, 54));
  assert.equal(embedded.maxByteChange, 1);
  assert.equal(embedded.touchedBytes, 400);
  assert.equal(embedded.changedBytes > 0, true);
  assert.equal(embedded.snapshot.length, 32);
});

test('stride is coprime and positions do not repeat', () => {
  const pixelBytes = 49_152;
  const { start, stride, gcd } = derivePositions(DEMO_PASSPHRASE, pixelBytes);
  assert.equal(start, 48_369);
  assert.equal(stride, 1_883);
  assert.equal(gcd, 1);

  const visited = new Set();
  let current = start;
  for (let index = 0; index < 14_064; index += 1) {
    assert.equal(visited.has(current), false);
    visited.add(current);
    current += stride;
    if (current >= pixelBytes) current -= pixelBytes;
  }
});

test('over-capacity message is rejected before embedding', async () => {
  const small = generateSampleBMP(16, 16);
  const before = new Uint8Array(small);
  await assert.rejects(
    embedBMP(small, 'X'.repeat(200), DEMO_PASSPHRASE),
    /too long.*183 bytes.*96 bytes/,
  );
  assert.deepEqual(small, before);
});

test('unsupported BMP variants are rejected', () => {
  const sample = generateSampleBMP();

  const badWidth = new Uint8Array(sample);
  new DataView(badWidth.buffer).setInt32(18, 127, true);
  assert.throws(() => parseBMP(badWidth), /multiple of 4/);

  const badDepth = new Uint8Array(sample);
  new DataView(badDepth.buffer).setUint16(28, 32, true);
  assert.throws(() => parseBMP(badDepth), /only 24-bit/);

  const compressed = new Uint8Array(sample);
  new DataView(compressed.buffer).setUint32(30, 1, true);
  assert.throws(() => parseBMP(compressed), /compressed/);
});

test('capacity calculator values are exact', () => {
  assert.deepEqual(capacityForDimensions(128, 128), {
    pixelBytes: 49_152,
    capacityBytes: 6_144,
    capacityChars: 7_012,
    usableChars: 2_000,
  });
});
