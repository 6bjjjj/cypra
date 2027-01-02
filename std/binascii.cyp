# Bytes as hexadecimal or base64 text and back, and checksums, like Python's binascii.
#
#     import binascii
#     print(binascii.hexlify(b"ab", "-"), binascii.unhexlify("6162"), binascii.crc32(b"ab"))
#
# The texts are bytes, as in Python; the functions that read accept a str too. There are no functions for uuencode and quoted-printable.

import zlib as _zlib

class Error(ValueError): pass
class Incomplete(Exception): pass

def _bytes(data) -> list[u8]:
    if isinstance(data, str): return data.encode()
    else: return data
# (for the functions that read)
def _ascii(data) -> list[u8]:
    d = _bytes(data)
    if isinstance(data, str) and not d.isascii(): raise ValueError("string argument should contain only ASCII characters")
    return d
def _separator(sep) -> str:
    if isinstance(sep, str): return sep
    else: return sep.decode("latin-1")
def hexlify(data, sep = "\0none", bytes_per_sep: int = 1) -> list[u8]:
    by = _separator(sep)
    if len(by) != 1 or not 127 < ord(by) < 256: return _bytes(data).hex(by, bytes_per_sep).encode()
    # the result is bytes, so any byte may stand between them
    return [u8(ord(by)) if c == 45 else c for c in _bytes(data).hex("-", bytes_per_sep).encode()]
def b2a_hex(data, sep = "\0none", bytes_per_sep: int = 1) -> list[u8]: return hexlify(data, sep, bytes_per_sep)
def unhexlify(hexstr) -> list[u8]:
    d = _ascii(hexstr)
    if len(d) & 1: raise Error("Odd-length string")
    out: list[u8] = []
    out.reserve(len(d) // 2)
    for i in range(0, len(d), 2):
        a, b = _digit(d[i]), _digit(d[i + 1])
        if a < 0 or b < 0: raise Error("Non-hexadecimal digit found")
        out.append(u8(a << 4 | b))
    return out
def a2b_hex(hexstr) -> list[u8]: return unhexlify(hexstr)
def _digit(b: u8) -> int: return int(b) - 48 if 48 <= b <= 57 else int(b | 32) - 87 if 97 <= (b | 32) <= 102 else -1
def crc32(data, value: int = 0) -> int: return _zlib.crc32(_bytes(data), value)

# Whole groups with vectors, where the processor has them: how many bytes, or characters from i on, these functions have used (perhaps none).
# They append to `out` within the memory that is reserved.
extern "b64.h" def cyc_encode(d: list[u8], out: list[u8], c62: u8, c63: u8) -> int threadsafe changes out
extern "b64.h" def cyc_decode(d: list[u8], i: int, out: list[u8]) -> int threadsafe changes out

_SET = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
def b2a_base64(data, newline: bool = True) -> list[u8]:
    out = _encode(_bytes(data), _SET)
    if newline: out.append(10)
    return out
def _encode(d: list[u8], set: list[u8]) -> list[u8]:
    n = len(d)
    out: list[u8] = []
    out.reserve((n + 2) // 3 * 4 + 1)
    i = cyc_encode(d, out, set[62], set[63])
    while i + 2 < n:
        v = int(d[i]) << 16 | int(d[i + 1]) << 8 | int(d[i + 2])
        out.append(set[v >> 18])
        out.append(set[v >> 12 & 63])
        out.append(set[v >> 6 & 63])
        out.append(set[v & 63])
        i += 3
    if i < n:
        two = i + 1 < n
        v = int(d[i]) << 16 | (int(d[i + 1]) << 8 if two else 0)
        out.append(set[v >> 18])
        out.append(set[v >> 12 & 63])
        out.append(set[v >> 6 & 63] if two else 61)
        out.append(61)
    return out
def a2b_base64(data, strict_mode: bool = False) -> list[u8]: return _decode(_bytes(data), _SET, strict_mode)
# Characters that are not in the set are skipped, unless `strict`
def _decode(d: list[u8], set: list[u8], strict: bool) -> list[u8]:
    value = [-1] * 256
    value[43], value[47] = 62, 63       # "+" and "/" stay what they are when the set has other characters for them
    for k in range(64): value[set[k]] = k
    n = len(d)
    out: list[u8] = []
    out.reserve(n // 4 * 3 + 3)
    if strict and n > 0 and d[0] == 61: raise Error("Leading padding not allowed")
    plain = set[62] == 43 and set[63] == 47
    i = 0
    have = 0            # characters of the current group, and their bits
    bits = 0
    pads = 0
    padding = False
    while i < n:
        if have == 0 and not padding:
            # whole groups of four without anything special, also behind the end of a line
            if plain: i += cyc_decode(d, i, out)
            while i + 3 < n:
                v = value[d[i]] << 18 | value[d[i + 1]] << 12 | value[d[i + 2]] << 6 | value[d[i + 3]]
                if v < 0: break
                out.append(u8(v >> 16))
                out.append(u8(v >> 8 & 255))
                out.append(u8(v & 255))
                i += 4
            if i >= n: break
        c = d[i]
        i += 1
        if c == 61:
            if strict and have == 0: raise Error("Excess padding not allowed")
            padding = True
            if have >= 2:
                pads += 1
                if have + pads >= 4:
                    if strict and i < n: raise Error("Excess data after padding")
                    have = 0
                    break
            continue
        v = value[c]
        if v < 0:
            if strict: raise Error("Only base64 data is allowed")
            continue
        if strict and padding: raise Error("Discontinuous padding not allowed")
        pads = 0
        if have == 1: out.append(u8((bits << 2 | v >> 4) & 255))
        elif have == 2: out.append(u8((bits << 4 | v >> 2) & 255))
        elif have == 3: out.append(u8((bits << 6 | v) & 255))
        bits = v
        have = have + 1 & 3
    if have == 1: raise Error(f"Invalid base64-encoded string: number of data characters ({len(out) // 3 * 4 + 1}) cannot be 1 more than a multiple of 4")
    if have > 0: raise Error("Incorrect padding")
    return out
