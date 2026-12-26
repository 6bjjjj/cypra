# a codec of its own: tables, a group of three bytes at a time, output of known size
#
# Encodes 128 KB and decodes the text again, 8192 times each, every time into a new buffer.
import time
from notify import notify, notify_with_pid

SYMBOLS = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
PAIRS = [u16(SYMBOLS[i >> 6]) | u16(SYMBOLS[i & 63]) << 8 for i in range(4096)]      # the two characters of 12 bits
VALUES: list[u8] = [255] * 256           # the 6 bits of a character, 255 for all that are not in the alphabet
for i, c in enumerate(SYMBOLS): VALUES[c] = u8(i)

def b64encode(d: list[u8]) -> list[u8]:
    n = len(d) // 3
    out: list[u8] = [0] * ((len(d) + 2) // 3 * 4)
    for g in range(n):
        i, o = 3 * g, 4 * g
        v = u32(d[i]) << 16 | u32(d[i + 1]) << 8 | d[i + 2]
        left, right = PAIRS[v >> 12], PAIRS[v & 4095]
        out[o] = u8(left & 255)
        out[o + 1] = u8(left >> 8)
        out[o + 2] = u8(right & 255)
        out[o + 3] = u8(right >> 8)
    rest = len(d) - 3 * n
    if rest > 0:
        v = u32(d[3 * n]) << 16 | (u32(d[3 * n + 1]) << 8 if rest == 2 else 0)
        out[4 * n] = SYMBOLS[v >> 18]
        out[4 * n + 1] = SYMBOLS[v >> 12 & 63]
        out[4 * n + 2] = SYMBOLS[v >> 6 & 63] if rest == 2 else 61
        out[4 * n + 3] = 61
    return out

def b64decode(d: list[u8]) -> list[u8]:
    if len(d) % 4 != 0: raise ValueError("Incorrect padding")
    pad = 0 if len(d) == 0 or d[-1] != 61 else 1 if d[-2] != 61 else 2
    n = len(d) // 4 - (1 if pad > 0 else 0)
    out: list[u8] = [0] * (3 * n + (3 - pad if pad > 0 else 0))
    seen: u8 = 0                         # all values together: only an invalid one sets the two upper bits
    for g in range(n):
        i, o = 4 * g, 3 * g
        a, b, c, e = VALUES[d[i]], VALUES[d[i + 1]], VALUES[d[i + 2]], VALUES[d[i + 3]]
        seen |= a | b | c | e
        out[o] = a *% 4 | b >> 4
        out[o + 1] = b *% 16 | c >> 2
        out[o + 2] = c *% 64 | e
    if pad > 0:
        a, b, c = VALUES[d[4 * n]], VALUES[d[4 * n + 1]], VALUES[d[4 * n + 2]] if pad == 1 else 0
        seen |= a | b | c
        out[3 * n] = a *% 4 | b >> 4
        if pad == 1: out[3 * n + 1] = b *% 16 | c >> 2
    if seen > 63: raise ValueError("Only base64 data is allowed")
    return out

STR_SIZE = 131072
TRIES = 8192

def main():
    for src, dst in [(b"hello", b"aGVsbG8="), (b"world", b"d29ybGQ=")]:
        assert b64encode(src) == dst
        assert b64decode(dst) == src

    data = b"a" * STR_SIZE
    text = b64encode(data)
    back = b64decode(text)

    notify_with_pid("Cypra")
    start = time.time()
    encoded = 0
    for _ in range(TRIES): encoded += len(b64encode(data))
    encoding = time.time() - start
    start = time.time()
    decoded = 0
    for _ in range(TRIES): decoded += len(b64decode(text))
    decoding = time.time() - start
    notify("stop")

    print(f"encode {data[:4].decode()}... to {text[:4].decode()}...: {encoded}, {encoding:.2f}")
    print(f"decode {text[:4].decode()}... to {back[:4].decode()}...: {decoded}, {decoding:.2f}")
