# Results of functions that make large lists on the way and give them back before they end: the result may lie where one of those was
def helper(n: int) -> int:
    a = [0] * n
    for i in range(n): a[i] = i * 3 % 7
    t = 0
    for i in range(0, n, 5): t += a[a[i]]
    return t

def row(n: int, k: int) -> list[int]:
    t = helper(n)
    parts = [str(t + i) for i in range(20)]
    return [len(parts) + t % 3 + k] * n

def line(n: int, k: int) -> str:
    t = helper(n)
    parts = [chr(97 + (t * 0 + i + k) % 26) for i in range(20)]
    return parts[0] * (n * 3)

def grown(n: int, k: int) -> list[int]:
    out: list[int] = []
    for i in range(n):
        out.append(i % 5 + k)
        if i % 30000 == 0 and helper(2000 + i) < 0: print("never")
    return out

def main():
    bad = 0
    rows: list[list[int]] = []
    lines: list[str] = []
    for k in range(120):
        x = row(40000 + k, k)
        first = x[0]
        rows.append(x)
        lines.append(line(20000 + k, k))
        y = grown(30000 + k, k)
        rows.append(y)
        if len(rows) > 8: rows = rows[2:]
        if len(lines) > 4: lines.pop(0)
        if x[0] != first or sum(x) != first * len(x): bad += 1
        for s in lines:
            if s.count(s[0]) != len(s): bad += 1
        for z in rows[::2]:
            if sum(z) != z[0] * len(z): bad += 1
        for z in rows[1::2]:
            if z[1] != z[0] + 1 or sum(z[:5]) != 10 + 5 * z[0] or z[-5] + 1 != z[-4] and z[-5] != z[0] + 4: bad += 1
    print("bad", bad, len(rows), len(lines))
main()
