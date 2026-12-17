# GhostPixel Algorithm

## Notation

- `W`: BMP width
- `H`: absolute BMP height
- `N`: pixel-byte count, `W * H * 3`
- `L`: message length in characters
- `P`: packed payload length in bytes
- `F`: complete frame length in bytes

## 1. BMP constraints

GhostPixel accepts an uncompressed 24-bit BMP when:

```text
W > 0
W MOD 4 = 0
H > 0
fileSize <= 399,360
pixelOffset + N <= fileSize
```

The width rule removes row padding:

```text
rowBytes = W * 3
W divisible by 4  =>  rowBytes divisible by 12
```

The pixel area can therefore be treated as one continuous byte array.

## 2. Capacity

One pixel byte stores one frame bit:

```text
capacityBytes = floor(N / 8)
P = ceil(L * 7 / 8)
F = 8 + P
```

Embedding requires:

```text
F <= capacityBytes
1 <= L <= 2,000
```

The theoretical character capacity is:

```text
floor((capacityBytes - 8) * 8 / 7)
```

For 128 × 128:

```text
N = 49,152
capacityBytes = 6,144
theoretical capacity = 7,012 characters
usable capacity = 2,000 characters
```

## 3. Seven-bit packing

Printable ASCII values fit in seven bits. Packing treats the message as a
little-endian bit stream:

```text
accumulator = 0
validBits = 0

for character in message:
    accumulator |= character << validBits
    validBits += 7
    while validBits >= 8:
        emit accumulator AND FFh
        accumulator >>= 8
        validBits -= 8

if validBits > 0:
    emit accumulator AND FFh
```

Unpacking reverses the process, extracting seven bits at a time and rejecting
values outside printable ASCII.

## 4. Frame

```text
Offset  Size  Field
0       4     "GHPX"
4       2     Original message length, little-endian
6       2     Checksum, little-endian
8       P     Packed message
```

The checksum is Fletcher-style:

```text
sum1 = 0
sum2 = 0
for byte in packed:
    sum1 = (sum1 + byte) MOD 255
    sum2 = (sum2 + sum1) MOD 255
checksum = (sum2 << 8) OR sum1
```

## 5. Passphrase hash

DJB2 converts the passphrase to a 32-bit value:

```text
hash = 5381
for character in passphrase:
    hash = hash * 33 + character   (modulo 2^32)
```

The typed passphrase is not stored in the image. In Assembly, its input buffer
is zeroed immediately after hashing.

## 6. XOR/ROL cipher

Cipher state:

```text
state = hash XOR 9E3779B9h
index = 0
```

For every frame byte:

```text
state = state * 1,664,525 + 1,013,904,223   (modulo 2^32)
key = state >> 24
rotate = (index MOD 7) + 1
cipher = ROL(plain XOR key, rotate)
index += 1
```

Decryption:

```text
plain = ROR(cipher, rotate) XOR key
```

The state and index continue across the header/payload boundary during
extraction. Restarting either one would decrypt the payload incorrectly.

## 7. Stride derivation

```text
start = hash MOD N
candidate = ((hash >> 16) MOD (N - 1)) + 1

while GCD(candidate, N) != 1:
    candidate += 1
    if candidate >= N:
        candidate = 1

stride = candidate
```

Position update:

```text
position = start
repeat for each frame bit:
    use position
    position += stride
    if position >= N:
        position -= N
```

One subtraction is enough because `position < N` and `stride < N`, so their sum
is less than `2N`.

### No-repeat proof

The visited positions are:

```text
start + k*stride MOD N
```

If two positions repeated before `N` steps, then `N` would divide
`(k2 - k1) * stride`. Because `GCD(stride, N) = 1`, `N` would have to divide
`k2 - k1`, which cannot happen for distinct step counts inside one cycle.
Therefore the sequence visits all `N` positions exactly once before repeating.

## 8. LSB embedding

Frame bits are processed least-significant bit first:

```text
bit = (frame[bitIndex / 8] >> (bitIndex MOD 8)) AND 1
pixelByte = (pixelByte AND FEh) OR bit
```

Only bit 0 is cleared and replaced. The resulting byte is either unchanged or
differs by exactly one.

## 9. Extraction validation

Extraction is deliberately staged:

1. Derive start and stride.
2. Extract 64 bits and decrypt the 8-byte header.
3. Require signature `GHPX`.
4. Require length between 1 and 2,000.
5. Require the complete frame to fit image capacity.
6. Continue extraction and decryption without restarting position or cipher.
7. Verify checksum.
8. Unpack and require printable ASCII.

A wrong passphrase changes the start, stride and key stream. A clean image
supplies ordinary pixel LSBs. Either case is expected to fail signature,
length, checksum or text validation.

## 10. Complexity

Let `F` be frame bytes and `N` be pixel bytes.

- Packing and encryption: `O(L + F)`
- Embedding and extraction: `O(F)` bit operations
- BMP validation: `O(1)` header work after file loading
- Additional memory: one complete BMP buffer plus fixed message/frame buffers

No floating-point arithmetic is used.
