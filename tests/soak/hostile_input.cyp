# Damaged input for every part of the library that reads what others have written: whatever comes in, the answer is a value or an exception, never a
# crash, and never a wait without end.     cypra run tests/soak/hostile_input.cyp [seed] [rounds]
import base64, binascii, configparser, csv, gzip, html, io, json, os, random, re, shlex, struct, sys, tempfile, time, wave, zipfile, zlib
import urllib.parse as parse
from datetime import datetime, date
from decimal import Decimal
from PIL import Image
import llm.gguf as gguf

rng = random.Random(int(sys.argv[1]) if len(sys.argv) > 1 else 1)
rounds = int(sys.argv[2]) if len(sys.argv) > 2 else 300
answers: dict[str, int] = {}
raised: dict[str, int] = {}
slow: list[str] = []

SPICE = [0, 1, 2, 0x7F, 0x80, 0xFF, 0xFE, 0x22, 0x5C, 0x5B, 0x7B, 0x2C, 0x0A, 0x0D, 0x25, 0x26, 0x3D, 0x2B, 0x2D, 0x2E, 0x65]
def damaged(b: bytes) -> bytes:
    out = list(b)
    for _ in range(1 + rng.randrange(6)):
        if not out: break
        at = rng.randrange(len(out))
        kind = rng.randrange(8)
        if kind == 0: out[at] = u8(rng.randrange(256))
        elif kind == 1: out[at] = u8(SPICE[rng.randrange(len(SPICE))])
        elif kind == 2: out[at] = u8(int(out[at]) ^ (1 << rng.randrange(8)))
        elif kind == 3: del out[at:]
        elif kind == 4: del out[at:at + 1 + rng.randrange(8)]
        elif kind == 5: out[at:at] = out[rng.randrange(len(out)):][:1 + rng.randrange(40)]
        elif kind == 6:
            for k in range(at, min(at + 4, len(out))): out[k] = u8(0xFF if rng.randrange(2) else 0)
        else: out[at:at] = [u8(SPICE[rng.randrange(len(SPICE))])] * (1 + rng.randrange(30))
    return bytes(out)
def text(b: bytes) -> str: return b.decode("utf-8", "replace")

def attempt(name: str, f):
    start = time.perf_counter()
    try:
        f()
        answers[name] = answers.get(name, 0) + 1
    except Exception as e:
        raised[name] = raised.get(name, 0) + 1
    took = time.perf_counter() - start
    if took > 5: slow.append(f"{name}: {took:.1f} s")

place = os.path.join(tempfile.mkdtemp(), "m.gguf")

def zipped() -> bytes:
    f = io.BytesIO()
    with zipfile.ZipFile(f, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("a.txt", "hello " * 50)
        z.writestr("dir/b.bin", bytes(range(200)))
    return f.getvalue()
def picture(kind: str) -> bytes:
    im = Image.new("RGB", (17, 11), (10, 200, 30))
    for x in range(11): im.putpixel((x, x), (x * 20, 255 - x, x))
    f = io.BytesIO()
    im.save(f, kind)
    return f.getvalue()
def sound() -> bytes:
    with wave.open(place + ".wav", "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(8000); w.writeframes(bytes(range(200)))
    with open(place + ".wav", "rb") as f: return f.read_bytes(-1)
def model() -> bytes:
    def s(t: str) -> bytes: return struct.pack("<Q", len(t)) + t.encode()
    b = b"GGUF" + struct.pack("<IQQ", 3, 2, 3)
    b += s("general.architecture") + struct.pack("<I", 8) + s("llama")
    b += s("general.alignment") + struct.pack("<II", 4, 32)
    b += s("tokenizer.ggml.tokens") + struct.pack("<IIQ", 9, 8, 3) + s("a") + s("b") + s("c")
    b += s("w1") + struct.pack("<IQQIQ", 2, 4, 4, 0, 0) + s("w2") + struct.pack("<IQIQ", 1, 8, 1, 64)
    b += bytes(32 - len(b) % 32) + bytes(200)
    return b

JSON = '{"name": "caf\\u00e9 \\ud83d\\ude00", "n": [1, -2.5e10, 3E-7, true, false, null], "deep": {"a": {"b": [[[]]]}}, "text": "line\\n\\t\\"q\\""}'.encode()
CSV = 'a,b,c\n1,"two, ""quoted""",3\r\n"multi\nline",,\n4,5,6\n'.encode()
INI = "[main]\nkey = value\nother: 5\n long\n[x y]\n; note\npath = %(key)s/z\n".encode()
HTML = "&lt;p&gt; &amp;&#65;&#x1F600; &eacute; &notanentity; &#99999999;".encode()
URL = "https://user:pw@example.org:8080/a/b;p?q=1&r=%C3%A9+x&r=2#frag".encode()
WORDS = """one 'two three' "four \\" five" six\\ seven # note""".encode()
PATTERNS = ["(a|b)*c+", r"^(\w+)\s*=\s*(.*?)$", r"(?P<x>\d{2,4})-(?P=x)", r"[^\W\d_]+(?=,)", r"(?<!a)b{0,3}?", r"\b(?:x|y(?:z|w))+\b"]
ZIP = zipped(); PNG = picture("PNG"); BMP = picture("BMP"); WAV = sound(); GGUF = model()
packed = zlib.compress(JSON * 20); gz = gzip.compress(CSV * 30)

def a_picture(b: bytes):
    im = Image.open(io.BytesIO(b))
    if im.width * im.height < 4_000_000: im.convert("RGB").getpixel((0, 0))
def a_zip(b: bytes):
    with zipfile.ZipFile(io.BytesIO(b)) as z:
        for i in z.infolist():
            if i.file_size < 10_000_000: z.read(i.filename)
def a_sound(b: bytes):
    with wave.open(io.BytesIO(b), "rb") as w: w.readframes(min(w.getnframes(), 100000))
def a_model(b: bytes):
    with open(place, "wb") as f: f.write(b)
    g = gguf.open_gguf(place)
    for t in g.tensors.values(): g.read(t)
def an_ini(t: str):
    c = configparser.ConfigParser()
    c.read_string(t)
    for s in c.sections():
        for k in c.options(s): c.get(s, k)
def a_pattern(p: str, t: str):
    r = re.compile(p)
    r.findall(t); r.sub("-", t); r.split(t)
def numbers(t: str):
    try: int(t)
    except ValueError: pass
    try: float(t)
    except ValueError: pass
    Decimal(t)
def dates(t: str):
    try: datetime.fromisoformat(t)
    except ValueError: pass
    try: date.fromisoformat(t)
    except ValueError: pass
    datetime.strptime(t, "%Y-%m-%d %H:%M:%S")

for i in range(rounds):
    j, c, n = damaged(JSON), damaged(CSV), damaged(INI)
    attempt("json", lambda: json.dumps(json.loads(text(j))))
    attempt("json bytes", lambda: json.loads(j))
    attempt("csv", lambda: [r for r in csv.reader(io.StringIO(text(c)))])
    attempt("csv dict", lambda: [r for r in csv.DictReader(io.StringIO(text(c)))])
    attempt("ini", lambda: an_ini(text(n)))
    h, u, w = damaged(HTML), damaged(URL), damaged(WORDS)
    attempt("html", lambda: html.escape(html.unescape(text(h))))
    attempt("url", lambda: parse.urlparse(text(u)).geturl())
    attempt("query", lambda: parse.parse_qs(parse.unquote(text(u))))
    attempt("shlex", lambda: shlex.split(text(w)))
    d1, d2, d3 = damaged(packed), damaged(gz), damaged(ZIP)
    attempt("zlib", lambda: zlib.decompress(d1))
    attempt("deflate", lambda: zlib.decompress(d1, -15))
    attempt("gzip", lambda: gzip.decompress(d2))
    attempt("zip", lambda: a_zip(d3))
    p1, p2 = damaged(PNG), damaged(BMP)
    attempt("png", lambda: a_picture(p1))
    attempt("bmp", lambda: a_picture(p2))
    s1, m1 = damaged(WAV), damaged(GGUF)
    attempt("wav", lambda: a_sound(s1))
    attempt("gguf", lambda: a_model(m1))
    e = damaged(base64.b64encode(JSON))
    attempt("base64", lambda: base64.b64decode(e))
    attempt("base32", lambda: base64.b32decode(damaged(base64.b32encode(CSV))))
    attempt("base85", lambda: base64.b85decode(damaged(base64.b85encode(CSV))))
    attempt("hex", lambda: binascii.unhexlify(damaged(binascii.hexlify(CSV))))
    attempt("struct", lambda: struct.unpack("<IHBq", e[:rng.randrange(30)]))
    attempt("numbers", lambda: numbers(text(damaged(b"-123456789.25e+17"))))
    attempt("dates", lambda: dates(text(damaged(b"2024-02-29 23:59:58"))))
    attempt("regex", lambda: a_pattern(text(damaged(PATTERNS[i % len(PATTERNS)].encode())), text(h)[:60]))
    attempt("utf-8", lambda: j.decode("utf-8"))
    attempt("utf-16", lambda: j.decode("utf-16"))

# deep and large on purpose
for t in ("[" * 200000, "{\"a\":" * 100000, "[" * 50000 + "]" * 50000, "\"" + "\\" * 99999, "1" * 100000, "-" + "0" * 50000 + "e" + "9" * 50000):
    attempt("json deep", lambda: json.loads(t))
attempt("zip bomb", lambda: zlib.decompress(zlib.compress(bytes(50_000_000)))[0:1])
for t in ("(" * 5000 + ")" * 5000, "a{1000}{1000}{1000}", "(a*)*b", "(?:" * 3000 + "a" + ")" * 3000, "[" + "a-z" * 20000 + "]"):
    attempt("regex large", lambda: re.compile(t).search("a" * 28))

names = sorted(set(list(answers) + list(raised)))
print("  ".join(f"{n} {answers.get(n, 0)}+{raised.get(n, 0)}" for n in names))
for s in slow: print("SLOW", s)
print("no crash in", sum(answers.values()) + sum(raised.values()), "attempts")
