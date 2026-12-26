# What a loop leaves in its variables is needed on some way only: compiler/src/cgen/after.rs. And three names for one list with few turns
def after_break(x: list[float], y: list[float], stop: int) -> str:
    q, d, seen = [0.0] * 8, -1.0, []
    for i in range(6):
        if i == stop: break
        for k in range(8):
            d = x[k] / (y[k] + i)
            q[k] = d
        if i % 2: continue
        d = 9.0
        seen.append(d)
    return f"{d} {q} {seen}"
def after_continue(x: list[float], y: list[float]) -> str:
    q, d, seen = [0.0] * 8, -1.0, []
    for i in range(5):
        if i > 2:
            seen.append(d)
            continue
        for k in range(8):
            d = x[k] / (y[k] + i)
            q[k] = d
    return f"{q} {seen}"
def in_while(x: list[float], y: list[float]) -> str:
    q, d, n = [0.0] * 8, 5.0, 0
    while d > 0.1 and n < 9:
        for k in range(8):
            d = x[k] / (y[k] + n * 3)
            q[k] = d
        n += 1
    return f"{n} {q}"
def loop_else(x: list[float], y: list[float], hit: int) -> str:
    q, d, t = [0.0] * 8, 5.0, 0.0
    for i in range(3):
        for k in range(8):
            d = x[k] / (y[k] + i)
            q[k] = d
        if i == hit: break
    else:
        t = d
    return f"{t} {q}"
def nested_reads(x: list[float], y: list[float], c: bool) -> float:
    q, d, r = [0.0] * 8, 2.0, 0.0
    for i in range(3):
        if c:
            for k in range(8):
                d = x[k] / y[k]
                q[k] = d
        else:
            r += d
        if i == 1: c = not c
    return r + sum(q)
def only_some(x: list[float], y: list[float]) -> str:
    q, d = [0.0] * 8, 2.0
    for k in range(8):
        e = x[k] / y[k]
        if e > 1.0: d = e
        q[k] = e
    return f"{d} {q}"
def closure(x: list[float], y: list[float]) -> str:
    q, d = [0.0] * 8, 2.0
    def show() -> str: return f"{d}"
    for k in range(8):
        d = x[k] / y[k]
        q[k] = d
    s = show()
    for k in range(5):
        d = x[k] * 2 / y[k]
        q[k] += d
    return s + show() + str(q)
def tries(x: list[float], y: list[float], z: list[float]) -> str:
    q, d, log = [0.0] * 8, 2.0, []
    for i in range(3):
        try:
            for k in range(8):
                d = x[k] / (y[k] - i)
                q[k] = d
            for k in range(8):
                d = q[k] / z[k]
                q[k] = d
        except ZeroDivisionError:
            log.append((i, k, d))
        finally:
            log.append((i, k, d + 1))
            d = 0.0
    return f"{q} {log}"
def ret_mid(x: list[float], y: list[float]) -> str:
    q = [0.0] * 8
    for i in range(9):
        for k in range(8):
            d = x[k] / (y[k] + i)
            q[k] = d
        if q[7] < 3.0: return f"{i} {k} {d} {q}"
    return "none"
def three(a: list[float], b: list[float], c: list[float], d: list[float]):
    for k in range(8):
        t = 1.0 / d[k]
        a[k] = t + 1
        b[k] = a[k] * t
        c[k] = b[k] - a[k]
        a[k] = c[k] * 0.5 + b[k]
        d[k] = a[k] + b[k] + c[k]
def conds(a: list[float], b: list[float], c: list[float]):
    for k in range(16):
        t = c[k] / b[k]
        if t > 1.0:
            a[k] = t
            b[k] = a[k] + 1
        elif t < 0.5: b[k] = -t
        c[k] = a[k] + b[k]
        if a[k] != a[k]: a[k] = 0.0
def base() -> tuple[list[float], list[float]]: return [k * 1.25 + 0.5 for k in range(80)], [3.0 / (k + 1) + 0.1 for k in range(80)]
def main():
    x, y = base()
    for s in range(-1, 7): print(after_break(x, y, s))
    print(after_continue(x, y)); print(in_while(x, y)); print(loop_else(x, y, 1), loop_else(x, y, 7))
    print(nested_reads(x, y, True), nested_reads(x, y, False)); print(only_some(x, y), only_some(y, x)); print(closure(x, y))
    z, y2 = y[:], y[:]
    z[4] = 0.0; y2[5] = 1.0; y2[2] = 2.0
    print(tries(x, y, y)); print(tries(x, y2, z)); print(tries(x, y2, y)); print(ret_mid(x, y))
    for code in range(256):
        l = [x[:16], y[:16], x[16:32], y[20:36]]
        p = [l[code & 3], l[code >> 2 & 3], l[code >> 4 & 3], l[code >> 6]]
        three(p[0], p[1], p[2], p[3])
        r = sum([sum(v) for v in l])
        try: conds(p[0], p[1], p[2])
        except ZeroDivisionError: print("zero", end=" ")
        print(code, r, [sum(v) for v in l])
main()
