# Lists that only one function knows, filled, walked over and made anew in loops whose checks have moved in front of them.
def refill(xs: list[int], n: int) -> int:
    s = 0
    for i in range(n):
        ys = [x + i for x in xs if x % 3 != i % 3]
        for k in range(len(ys)): s = (s * 31 + ys[k]) % 1000003
        ys.append(i)
        for k in range(1, len(ys)): s += ys[k] - ys[k - 1]
    return s
def two(xs: list[int], n: int) -> tuple[int, int, int]:
    small: list[int] = []
    large: list[int] = []
    for x in xs:
        if x < n: small.append(x)
        else: large.append(x)
    t = 0
    for i in range(min(len(small), len(large))): t += small[i] * large[i]
    return len(small), len(large), t
def old_one(xs: list[int]) -> list[int]:              # the loop goes on with the list that it began with
    ys = [x for x in xs]
    out = []
    for i, y in enumerate(ys):
        if i == 2: ys = [y, y]
        out.append(y + len(ys))
        if len(ys) < 60: ys.append(y)
    return out + ys
def rows(n: int, m: int) -> int:
    s = 0
    for i in range(n):
        row = [0] * m
        for j in range(m): row[j] = i * j % 7
        for j in range(m - 1): row[j] += row[j + 1]
        prev = row[:]
        for j in range(1, m): row[j] = prev[j - 1] + prev[j]
        s = (s * 7 + row[m - 1] + prev[0]) % 1000003 if m > 0 else s
    return s
def sizes(n: int) -> list[int]:
    buf: list[int] = []
    out = []
    for i in range(n):
        buf.append(i * i)
        if len(buf) == 7:
            t = 0
            for k in range(len(buf)): t += buf[k] * (k + 1)
            out.append(t)
            buf = []
    return out + buf
def stack(n: int) -> int:
    st = [n]
    s = 0
    while len(st) > 0:
        x = st.pop()
        s += x
        if x > 1:
            st.append(x // 2)
            st.append(x - x // 2 - 1)
        if len(st) > 5: s -= st[len(st) - 2]
    return s
def words(n: int) -> str:
    out = []
    for i in range(n):
        w = [chr(97 + (i * k) % 26) for k in range(i % 5 + 1)]
        w[len(w) - 1] = w[0]
        out.append("".join(w))
    return " ".join([w for w in out if w[0] != "b"]) + ",".join([str(k * k) for k in range(n) if k % 4 == 1])
def digits(xs: list[int]) -> list[int]:
    out: list[int] = []
    for x in xs:
        ds: list[int] = []
        while x > 0:
            ds.append(x % 10)
            x //= 10
        i, j = 0, len(ds) - 1
        while i < j:
            ds[i], ds[j] = ds[j], ds[i]
            i += 1
            j -= 1
        for d in ds: out.append(d)
    return out
def caught(xs: list[int], n: int) -> list[int]:
    ys = [0, 0]
    for i in range(n):
        try:
            ys = [xs[i], xs[i + 1]]
            for k in range(3): ys.append(ys[k] + xs[i + k])
        except IndexError: ys.append(-i)
    return ys
def main():
    xs = [(i * 37 + 11) % 101 for i in range(70)]
    print(refill(xs, 9), refill([], 3), refill([4], 5))
    print(two(xs, 50), two(xs, 0), two([], 5))
    print(old_one(xs[:9]), old_one([1, 2, 3]))
    print(rows(9, 13), rows(3, 1), rows(3, 0), sizes(40), stack(200))
    print(words(14))
    print(digits(xs[:12]), digits([0, 1200, 7]))
    print(caught(xs, 4), caught(xs[:3], 5))
main()
