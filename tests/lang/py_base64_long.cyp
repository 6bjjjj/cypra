# base64 of all lengths and with every kind of text: whole groups run with vectors of 32 bytes (std/b64.h), the rest and all that is
# unusual in the loops of binascii.cyp
import base64, binascii, random

random.seed(3)
data = bytes([random.randrange(256) for _ in range(700)])
def crc(b) -> int: return binascii.crc32(b)
for n in list(range(130)) + [255, 256, 257, 383, 384, 500, 700]:
    d = data[:n]
    e = base64.b64encode(d)
    u = base64.urlsafe_b64encode(d)
    assert len(e) == (n + 2) // 3 * 4
    assert base64.b64decode(e) == d and base64.b64decode(e, validate=True) == d and base64.urlsafe_b64decode(u) == d
    if n % 10 == 0: print(n, crc(e), crc(u), e[-8:].decode(), base64.b64encode(d, b"!?")[:12].decode())
for k in range(256):                 # every value of a byte, at every place of a group
    d = bytes([k] * 97)
    assert base64.b64decode(base64.b64encode(d)) == d
print(crc(b"".join([base64.b64encode(bytes([k] * 97)) for k in range(256)])))

# every character in a long text: outside of the alphabet it is skipped, or an error
def attempt(t: bytes, strict: bool) -> str:
    try: return str(crc(base64.b64decode(t, validate=strict)))
    except binascii.Error: return "error"
text = base64.b64encode(data[:150])
seen: list[str] = []
for c in range(256):
    t = text[:77] + bytes([c]) + text[78:]
    seen.append(attempt(t, False))
    seen.append(attempt(t, True))
print(crc(" ".join(seen).encode()), seen.count("error"))
seen = []
for at in range(len(text)):
    for t in (text[:at] + b"\n" + text[at:], text[:at] + text[at + 1:], text[:at] + b"=" + text[at:], text[:at] + b"= =" + text[at:], text[:at] + b"*" + text[at + 1:]):
        seen.append(attempt(t, False))
        seen.append(attempt(t, True))
print(crc(" ".join(seen).encode()), seen.count("error"))

lines = base64.encodebytes(data)
print(len(lines), crc(lines), base64.decodebytes(lines) == data, base64.b64decode(lines.replace(b"\n", b"\r\n")) == data)
print(base64.b64decode(b"\n \t" * 40 + text + b"\n" * 50) == data[:150], base64.b64decode(b"=" + text) == data[:150])
print(base64.b64decode(text.decode()) == data[:150], binascii.a2b_base64(text) == data[:150], binascii.b2a_base64(data[:60]))
