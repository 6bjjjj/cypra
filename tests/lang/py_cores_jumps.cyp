# Loops on all cores whose rounds jump out of a `try`: what happened before the error stays.
def work(n: int) -> int:
    t = 0
    for k in range(200): t += (n * k) % 7
    return t
def check(n: int) -> int:
    if n % 5 == 0: raise ValueError(f"no {n}")
    return n
def rounds(n: int):
    t, u, most, hits = 0, 0, 0, 0
    xs = [0] * n
    texts: list[str] = []
    for i in range(n):
        try:
            t += work(i) // 7
            u -= i
            xs[i] += 1
            t += check(i)
            xs[i] += 10
        except ValueError as e:
            t += 1000
            hits += 1
            texts.append(str(e))
        finally: u += work(i) % 3
        if t % 2: u += 1
    print(t, u, hits, xs[:12], texts[:3], len(texts))
    for i in range(n):
        k = 0
        try:
            for j in range(9):
                k += j
                most = max(most, work(i + j))
                if j == i % 11: k += 10 // (j - 3)
                t += k
        except ZeroDivisionError: t -= k
        xs[i] = k
    print(t, most, xs[:14])
total, seen = 0, 0
for i in range(90):
    v = i
    try:
        total += work(i) % 11
        v += 1
        seen += check(v)
        v += 1
    except ValueError: seen -= v
    total += v
print(total, seen)
rounds(100)
