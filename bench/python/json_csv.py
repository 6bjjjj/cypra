# json and csv as a program uses them; the same text for Cypra and for CPython. Each line: name, best time of one round in ms, checksum
import csv, io, json, time, zlib

def document(n):
    parts = []
    for k in range(n):
        name = "".join([chr(97 + (k * 7 + i * i * 5 + 3) % 26) for i in range(4 + k * 13 % 21)])
        tags = ", ".join([f'"tag{(k + 3) * (i + 5) % 41}"' for i in range(k % 5)])
        parts.append(f'{{"id": {k}, "name": "{name}", "price": {(k * 7919 % 100000) / 100}, "tags": [{tags}], "in_stock": {"true" if k % 3 else "false"}}}')
    return "[" + ", ".join(parts) + "]"

def table(n):
    out = io.StringIO()
    w = csv.writer(out)
    for k in range(n):
        name = "".join([chr(97 + (k * 11 + i * i * 3) % 26) for i in range(3 + k * 5 % 18)])
        w.writerow([str(k), name, f"{k * 37 % 10000 / 100:.3f}", "a, b" if k % 7 == 0 else "plain", "x" * (k % 60)])
    return out.getvalue()

def report(name, best, text):
    print(name, f"{best * 1000:.4f}", zlib.crc32(text.encode()))

def main():
    rounds = 25
    text = document(4000)
    v = json.loads(text)
    small = '{"type": "move", "id": 17, "x": 1.5, "y": -2.25, "ok": true, "name": "player one"}'
    message = json.loads(small)
    escapes = 'line "one"\n\tC:\\dir\\file \u00e9\u20ac end\n' * 200
    data = table(5000)
    rows = list(csv.reader(io.StringIO(data)))
    best, s = 1e9, ""
    for _ in range(rounds):
        t = time.perf_counter()
        u = json.loads(text)
        best = min(best, time.perf_counter() - t)
        s = str(len(u))
    report("json_read_big", best, s)
    best = 1e9
    for _ in range(rounds):
        t = time.perf_counter()
        s = json.dumps(v)
        best = min(best, time.perf_counter() - t)
    report("json_write_big", best, s)
    best = 1e9
    for _ in range(rounds):
        t = time.perf_counter()
        s = json.dumps(v, indent=2)
        best = min(best, time.perf_counter() - t)
    report("json_write_indent", best, s)
    best, n = 1e9, 0
    for _ in range(rounds):
        t = time.perf_counter()
        n = 0
        for _ in range(5000): n += len(json.loads(small))
        best = min(best, time.perf_counter() - t)
    report("json_read_5000_small", best, str(n))
    best, n = 1e9, 0
    for _ in range(rounds):
        t = time.perf_counter()
        n = 0
        for _ in range(5000): n += len(json.dumps(message))
        best = min(best, time.perf_counter() - t)
    report("json_write_5000_small", best, str(n))
    best = 1e9
    for _ in range(rounds):
        t = time.perf_counter()
        s = json.dumps(escapes)
        best = min(best, time.perf_counter() - t)
    report("json_write_escapes", best, s)
    best, n = 1e9, 0
    for _ in range(rounds):
        t = time.perf_counter()
        n = 0
        for row in csv.reader(io.StringIO(data)): n += len(row[1]) + len(row)
        best = min(best, time.perf_counter() - t)
    report("csv_read", best, str(n))
    best = 1e9
    for _ in range(rounds):
        out = io.StringIO()
        t = time.perf_counter()
        csv.writer(out).writerows(rows)
        best = min(best, time.perf_counter() - t)
        s = out.getvalue()
    report("csv_write", best, s)

main()
