# The library inside of parallel loops: patterns, big numbers, dates and the like that all iterations share and nobody changes. Each line compares with the ordinary loop.
import re, json, math, base64, string, textwrap, statistics, fractions, datetime, itertools, collections, bisect, heapq, random, struct, csv, io, html, difflib, zlib, copy, functools, operator, calendar, colorsys, binascii, shlex, cmath
import urllib.parse, bits, simd
from decimal import Decimal
from fractions import Fraction
from bigint import BigInt
from collections import Counter, deque, OrderedDict

WORD = re.compile(r"\w+")
PAIR = re.compile(r"(\w+)=(\d+)")
SPACES = re.compile(r"\s+")
BIG = BigInt(10) ** 40 + 7
TENTH = Decimal("0.1")
THIRD = Fraction(1, 3)
START = datetime.date(2024, 1, 31)
TEXTS = [f"key{i}=value{i % 7}, n{i}={i * 37 % 101}   and  some words {i} über" for i in range(40)]
TABLE = {f"k{i}": [i, i * i] for i in range(50)}
SORTED = [i * 3 for i in range(100)]
KEYS = {"a", "b", "k3"}

def patterns(i: int) -> str:
    t = TEXTS[i % 40]
    m = PAIR.search(t)
    return f"{WORD.findall(t)[:3]} {SPACES.sub(' ', t)[:20]} {len(SPACES.split(t))} {m.group(1) if m is not None else ''} {[x.start() for x in WORD.finditer(t)][:4]} {bool(WORD.match(t))} {bool(re.fullmatch(r'.*\d.*', t))}"
def big(i: int) -> str: return f"{BIG * i + 1} {str(BIG)[:3]} {BIG % (i + 2)} {BIG // (i + 3)} {int((BigInt(3) ** (i + 100)) % BigInt(1000003))} {BIG > BigInt(i)}"
def decimals(i: int) -> str: return f"{TENTH * i} {Decimal('1.10') * i + TENTH} {round(Decimal(i) / 7, 3)} {THIRD * i + Fraction(i, 6)}"
def dates(i: int) -> str:
    d = START + datetime.timedelta(days=i * 17)
    return f"{d.isoformat()} {d.strftime('%d.%m.%Y %A')} {(d - START).days} {calendar.monthrange(d.year, d.month)} {datetime.datetime(2024, 1, 1, i % 24, 5).isoformat()}"
def texts(i: int) -> str:
    t = TEXTS[i % 40]
    return f"{t.upper()[:9]} {t.split(',')[0]} {textwrap.fill(t, 20).count(chr(10))} {html.escape('<' + t[:4] + '>')} {urllib.parse.quote(t[-6:])} {string.capwords(t)[:12]} {shlex.split(t)[:2]} {'-'.join(sorted(KEYS))}"
def codes(i: int) -> str:
    b = TEXTS[i % 40].encode()
    return f"{base64.b64encode(b)[:10]} {base64.b64decode(base64.b64encode(b)) == b} {zlib.crc32(b)} {zlib.decompress(zlib.compress(b)) == b} {binascii.hexlify(b[:3])} {struct.pack('<IH', i, 7).hex()} {struct.unpack('<IH', struct.pack('<IH', i, 7))}"
def data(i: int) -> str:
    v = json.loads(json.dumps({"i": i, "list": TABLE[f"k{i % 50}"], "t": TEXTS[i % 40]}))
    rows = list(csv.reader(io.StringIO("a,b\n1,\"x,y\"\n")))
    return f"{v['i']} {v['list']} {rows} {copy.deepcopy(TABLE['k3'])}"
def containers(i: int) -> str:
    c = Counter(TEXTS[i % 40])
    d: dict[str, list[int]] = {}
    for x in SORTED[:9]: d.setdefault("even" if x % 2 == 0 else "odd", []).append(x + i)
    q = deque([1, 2, 3], maxlen=3)
    q.append(i)
    h = [i % 5, 3, 9]
    heapq.heapify(h)
    return f"{c.most_common(2)} {d} {list(q)} {heapq.heappop(h)} {bisect.bisect_left(SORTED, i)} {list(itertools.accumulate(SORTED[:4]))} {functools.reduce(operator.add, SORTED[:5], i)} {'k3' in KEYS} {len(TABLE)}"
def numbers(i: int) -> str:
    r = random.Random(i)
    return f"{r.randint(1, 1000)} {r.random():.6f} {statistics.mean(SORTED[:7]) + i} {statistics.median(SORTED)} {math.gcd(i, 12)} {math.sqrt(i):.4f} {colorsys.rgb_to_hsv(0.2, 0.4, i / 40)[2]:.3f} {abs(cmath.sqrt(-i - 1)):.4f}"
def likeness(i: int) -> str: return f"{difflib.SequenceMatcher(None, TEXTS[i % 40], TEXTS[3]).ratio():.4f} {difflib.get_close_matches('key', ['kez', 'other'])}"

def main():
    n = 60
    for name, f in [("patterns", patterns), ("big", big), ("decimals", decimals), ("dates", dates), ("texts", texts), ("codes", codes), ("data", data), ("containers", containers), ("numbers", numbers), ("likeness", likeness)]: print(name, end=" ")
    print()
    print(parallel [patterns(i) for i in range(n)] == [patterns(i) for i in range(n)], patterns(5))
    print(parallel [big(i) for i in range(n)] == [big(i) for i in range(n)], big(5))
    print(parallel [decimals(i) for i in range(n)] == [decimals(i) for i in range(n)], decimals(5))
    print(parallel [dates(i) for i in range(n)] == [dates(i) for i in range(n)], dates(5))
    print(parallel [texts(i) for i in range(n)] == [texts(i) for i in range(n)], texts(5))
    print(parallel [codes(i) for i in range(n)] == [codes(i) for i in range(n)], codes(5))
    print(parallel [data(i) for i in range(n)] == [data(i) for i in range(n)], data(5))
    print(parallel [containers(i) for i in range(n)] == [containers(i) for i in range(n)], containers(5))
    print(parallel [numbers(i) for i in range(n)] == [numbers(i) for i in range(n)], numbers(5))
    print(parallel [likeness(i) for i in range(n)] == [likeness(i) for i in range(n)], likeness(5))
main()
