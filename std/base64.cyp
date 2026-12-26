# Base64, base32, base16 (hex) and base85: bytes as printable text and back, like Python's base64.
#
#     import base64
#     print(base64.b64encode("héllo".encode()).decode())        # aMOpbGxv
#     print(base64.b64decode("aMOpbGxv").decode())              # héllo
#
# As in Python the encoders return bytes: add .decode() for a str. They also take a str, which stands for its UTF-8 bytes; the
# decoders take a str or bytes. Malformed input raises binascii.Error, which is a ValueError.

import binascii as _b
from binascii import Error as _Error

_B32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
_B32HEX = "0123456789ABCDEFGHIJKLMNOPQRSTUV"

def _bytes(data) -> list[u8]:
    if isinstance(data, str): return data.encode()
    else: return data

def _with(altchars) -> list[u8]:
    # the set with other characters in place of "+" and "/"
    if altchars is None: return _b._SET
    else:
        a = _bytes(altchars)
        if len(a) != 2: raise ValueError("altchars must be 2 characters")
        return _b._SET[:62] + a
def b64encode(s, altchars=None) -> list[u8]: return _b._encode(_bytes(s), _with(altchars))
# Characters that do not belong to the alphabet are skipped; with `validate` they raise binascii.Error, and so does
# anything unusual about the padding.
def b64decode(s, altchars=None, validate: bool = False) -> list[u8]: return _b._decode(_b._ascii(s), _with(altchars), validate)
def standard_b64encode(s) -> list[u8]: return b64encode(s)
def standard_b64decode(s) -> list[u8]: return b64decode(s)
# With "-" and "_", which need no quoting in URLs and file names
def urlsafe_b64encode(s) -> list[u8]: return b64encode(s, "-_")
def urlsafe_b64decode(s) -> list[u8]: return b64decode(s, "-_")
# In lines of 76 characters, as in e-mails
def encodebytes(s: list[u8]) -> list[u8]:
    out: list[u8] = []
    for i in range(0, len(s), 57): out.extend(_b.b2a_base64(s[i:i + 57]))
    return out
def decodebytes(s: list[u8]) -> list[u8]: return _b.a2b_base64(s)

def b32encode(s) -> list[u8]: return _encode32(_bytes(s), _B32.encode())
# The other alphabet, whose texts are in the order of the numbers
def b32hexencode(s) -> list[u8]: return _encode32(_bytes(s), _B32HEX.encode())
def _encode32(d: list[u8], set: list[u8]) -> list[u8]:
    out: list[u8] = []
    out.reserve((len(d) + 4) // 5 * 8)
    bits = 0
    have = 0
    for b in d:
        bits = (bits << 8 | int(b)) & 0xFFFF
        have += 8
        while have >= 5:
            have -= 5
            out.append(set[bits >> have & 31])
    if have > 0: out.append(set[bits << (5 - have) & 31])
    while len(out) & 7 != 0: out.append(61)
    return out

# `casefold` accepts lower case too.
def b32decode(s, casefold: bool = False) -> list[u8]: return _decode32(_b._ascii(s), casefold, _B32.encode())
def b32hexdecode(s, casefold: bool = False) -> list[u8]: return _decode32(_b._ascii(s), casefold, _B32HEX.encode())
def _decode32(s: list[u8], casefold: bool, set: list[u8]) -> list[u8]:
    d = s.upper() if casefold else s
    value = [-1] * 256
    for k in range(32): value[set[k]] = k
    if len(d) % 8 != 0: raise _Error("Incorrect padding")
    n = len(d)
    while n > 0 and d[n - 1] == 61: n -= 1
    out: list[u8] = []
    bits = 0
    have = 0
    for i in range(n):
        v = value[d[i]]
        if v < 0: raise _Error("Non-base32 digit found")
        bits = (bits << 5 | v) & 0xFFFF
        have += 5
        if have >= 8:
            have -= 8
            out.append(u8(bits >> have & 255))
    if len(d) - n not in (0, 1, 3, 4, 6): raise _Error("Incorrect padding")
    return out

# Upper-case hex digits
def b16encode(s) -> list[u8]:
    d = _bytes(s)
    set = b"0123456789ABCDEF"
    out: list[u8] = []
    out.reserve(len(d) * 2)
    for b in d:
        out.append(set[b >> 4])
        out.append(set[b & 15])
    return out

def b16decode(s, casefold: bool = False) -> list[u8]:
    d = _bytes(s)
    out: list[u8] = []
    v = 0
    for i, b in enumerate(d):
        c = int(b)
        h = c - 48 if c >= 48 and c <= 57 else c - 55 if c >= 65 and c <= 70 else c - 87 if casefold and c >= 97 and c <= 102 else -1
        if h < 0: raise _Error("Non-base16 digit found")
        if i & 1: out.append(u8(v << 4 | h))
        v = h
    if len(d) & 1: raise _Error("Odd-length string")
    return out

# ---------------------------------------------------------------- base85: four bytes in five characters
_B85 = b"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz!#$%&()*+-;<=>?@^_`{|}~"
# The characters from `first` on, or those of `set`. `short`: z for four zeros, `spaces`: y for four spaces
def _encode85(d: list[u8], set: list[u8], pad: bool, short: bool, spaces: bool) -> list[u8]:
    out: list[u8] = []
    out.reserve(len(d) // 4 * 5 + 5)
    for i in range(0, len(d), 4):
        n = min(len(d) - i, 4)
        x = 0
        for k in range(4): x = x << 8 | (int(d[i + k]) if k < n else 0)
        whole = n == 4 or pad
        if short and x == 0 and whole: out.append(122)
        elif spaces and x == 0x20202020 and whole: out.append(121)
        else:
            c = [u8(0)] * 5
            for k in range(4, -1, -1):
                c[k] = set[x % 85]
                x //= 85
            out.extend(c[:5 if whole else n + 1])
    return out
def b85encode(b, pad: bool = False) -> list[u8]: return _encode85(_bytes(b), _B85, pad, False, False)
def b85decode(b) -> list[u8]:
    d = _b._ascii(b)
    value = [-1] * 256
    for k in range(85): value[_B85[k]] = k
    out: list[u8] = []
    for i in range(0, len(d), 5):
        x = 0
        n = min(len(d) - i, 5)
        for k in range(5):
            v = value[d[i + k]] if k < n else 84
            if v < 0: raise ValueError(f"bad base85 character at position {i + k}")
            x = x * 85 + v
        if x > 0xFFFFFFFF: raise ValueError(f"base85 overflow in hunk starting at byte {i}")
        for k in range(n - 1): out.append(u8(x >> 24 - 8 * k & 255))
    return out
# The form of Adobe: lines of `wrapcol` characters, `adobe`: between <~ and ~>
def a85encode(b, *, foldspaces: bool = False, wrapcol: int = 0, pad: bool = False, adobe: bool = False) -> list[u8]:
    r = _encode85(_bytes(b), [u8(33 + k) for k in range(85)], pad, True, foldspaces)
    if adobe: r = b"<~" + r
    if wrapcol != 0:
        n = max(2 if adobe else 1, wrapcol)
        out: list[u8] = []
        for i in range(0, len(r), n):
            if i > 0: out.append(10)
            out.extend(r[i:i + n])
        if adobe and (len(r) - 1) % n + 3 > n: out.append(10)
        r = out
    return r + b"~>" if adobe else r
def a85decode(b, *, foldspaces: bool = False, adobe: bool = False, ignorechars: list[u8] = b" \t\n\r\v") -> list[u8]:
    d = _b._ascii(b)
    if adobe:
        if not d.endswith(b"~>"): raise ValueError("Ascii85 encoded byte sequences must end with b'~>'")
        d = d[2 if d.startswith(b"<~") else 0:len(d) - 2]
    out: list[u8] = []
    x = 0
    have = 0
    for i in range(len(d) + 4):
        c = d[i] if i < len(d) else u8(117)         # (four times the last digit completes what is there)
        if 33 <= c <= 117:
            x = x * 85 + int(c) - 33
            have += 1
            if have == 5:
                if x > 0xFFFFFFFF: raise ValueError("Ascii85 overflow")
                for k in range(4): out.append(u8(x >> 24 - 8 * k & 255))
                x = have = 0
        elif c == 122 or c == 121 and foldspaces:
            if have > 0: raise ValueError(f"{chr(int(c))} inside Ascii85 5-tuple")
            out.extend([u8(0 if c == 122 else 32)] * 4)
        elif c not in ignorechars: raise ValueError(f"Non-Ascii85 digit found: {chr(int(c))}")
    return out[:len(out) - (4 - have)]
