import json, re, csv, heapq, hashlib, base64, random, statistics, bisect, textwrap, time
from collections import Counter, deque, defaultdict
from datetime import datetime, timedelta

names = ["ali", "sara", "omar", "zainab", "hassan", "noor", "mustafa", "fatima"]
records = [{"id": str(i), "name": names[i % 8], "city": "Zürich" if i % 3 else "Malmö", "score": str(i * 7 % 1000)} for i in range(60000)]
text = " ".join([f"user{i % 977}@mail{i % 13}.com, tel 07{i * 7919 % 100000000:08d}; order #{i}" for i in range(40000)])
rows = [[str(i), names[i % 8], str(i * 31 % 1000)] for i in range(150000)]

def bench_json_dumps(): return len(json.dumps(records, ensure_ascii=False))
blob = json.dumps(records, ensure_ascii=False)
def bench_json_loads(): return len(json.loads(blob))
email = re.compile(r"[a-z0-9]+@[a-z0-9]+\.com")
def bench_re_findall(): return len(email.findall(text))
def bench_re_sub(): return len(re.compile(r"\d{4,}").sub("#", text))
def bench_csv():
    lines = [",".join(r) for r in rows]
    n = 0
    for r in csv.reader(lines): n += int(r[2])
    return n
def bench_split_join():
    n = 0
    for i in range(20): n += len(" ".join([w.upper() for w in text.split(" ")]))
    return n
def bench_counter():
    c = Counter(text.split(" "))
    return len(c) + c["tel"]
def bench_defaultdict():
    g = defaultdict(list)
    for r in rows: g[r[1]].append(int(r[2]))
    return sum([max(v) for v in g.values()])
def bench_heapq():
    h: list[int] = []
    for i in range(300000): heapq.heappush(h, i * 7919 % 1000003)
    s = 0
    for i in range(300000): s = (s * 31 + heapq.heappop(h)) % 1000000007
    return s
def bench_deque():
    d = deque([0])
    s = 0
    for i in range(1000000):
        d.append(i)
        if len(d) > 100: s += d.popleft()
    return s
def bench_bisect():
    xs = list(range(0, 1000000, 3))
    s = 0
    for i in range(500000): s += bisect.bisect_left(xs, i * 7 % 1000000)
    return s
data = ("cypra" * 1000000).encode()
def bench_sha256(): return len(hashlib.sha256(data).hexdigest())
def bench_md5(): return len(hashlib.md5(data).hexdigest())
def bench_base64(): return len(base64.b64decode(base64.b64encode(data)))
def bench_datetime():
    d = datetime(2024, 1, 1, 8, 30)
    n = 0
    for i in range(100000):
        d = d + timedelta(minutes=17)
        n += len(d.strftime("%Y-%m-%d %H:%M"))
    return n
def bench_random():
    r = random.Random(5)
    n = 0
    for i in range(1000000):
        n += r.randint(1, 100)
    return abs(n - 50500000) < 200000
def bench_statistics(): return round(statistics.stdev([float(i % 1000) for i in range(200000)]), 6)
def bench_textwrap(): return len(textwrap.fill(text[:300000], 72)) > 0

def run(name, f):
    best = 1e9
    result = ""
    for i in range(3):
        t = time.perf_counter()
        r = f()
        best = min(best, time.perf_counter() - t)
        result = str(r)
    print(f"{name}|{best * 1000:.2f}|{result}")
run("json.dumps", bench_json_dumps)
run("json.loads", bench_json_loads)
run("re.findall", bench_re_findall)
run("re.sub", bench_re_sub)
run("csv", bench_csv)
run("split + upper + join", bench_split_join)
run("Counter", bench_counter)
run("defaultdict", bench_defaultdict)
run("heapq", bench_heapq)
run("deque", bench_deque)
run("bisect", bench_bisect)
run("sha256", bench_sha256)
run("md5", bench_md5)
run("base64", bench_base64)
run("datetime", bench_datetime)
run("random", bench_random)
run("statistics", bench_statistics)
run("textwrap", bench_textwrap)
