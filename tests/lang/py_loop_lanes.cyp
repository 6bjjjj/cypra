# Loops whose rounds hold a loop with a different number of steps each run side by side (compiler/src/cgen/masks.rs). What they do has to be what they
# do one after the other: errors, output and values at the same place, and nothing of rounds that are never reached.
from math import sqrt


def steps(cr, ci, limit):
    zr, zi = 0.0, 0.0
    for i in range(limit):
        if zr * zr + zi * zi > 4.0:
            return i
        zr, zi = zr * zr - zi * zi + cr, 2.0 * zr * zi + ci
    return limit


def halves(n):
    c = 0
    while n != 1:
        n = n // 2 if n % 2 == 0 else 3 * n + 1
        c += 1
    return c


def root(a):
    x = a if a > 1.0 else 1.0
    while abs(x * x - a) > 1e-12 * a:
        x = 0.5 * (x + a / x)
    return x


def never(n):                   # does not end for n <= 0
    c = 0
    while n != 1:
        n = n // 2 if n % 2 == 0 else 3 * n + 1
        c += 1
        if n == 0:
            c = 0
    return c


def picture(w, h):
    rows = []
    for y in range(h):
        row = ""
        for x in range(w):
            row += " .:-=+*#%@"[steps(3.0 * x / w - 2.2, 2.4 * y / h - 1.2, 9)]
        rows.append(row)
    return rows


for line in picture(64, 20):
    print(line)
print(sum(steps(x / 100 - 1.5, 0.3, 200) for x in range(200)), max(halves(n) for n in range(1, 300)))
print(sum(root(i * 0.5) for i in range(1, 100)))

# the round with n == 0 is never reached, and the output of the rounds before it is there
for n in range(20, -20, -1):
    if n < 1:
        print("stop at", n)
        break
    c = never(n)
    print(n, c, end="; ")
seen = []
for n in range(20, -20, -1):
    c = never(n)
    seen.append(c)
    if n == 1:
        break
print(seen, n, c)


def divide(top, at):
    total = 0.0
    x = 0.0
    k = 0
    try:
        for i in range(top):
            x = i * 1.0
            k = 0
            while x < 50.0:
                x += 1.0 + 10.0 / (at - i)
                k += 1
                if k > 100:
                    break
            total += x
            if i % 5 == 0:
                print("round", i, k)
    except ZeroDivisionError as e:
        print("error", type(e).__name__, i, k > 0, total)
        return
    print("done", total, i, x, k)


for at in (0, 1, 7, 15, 16, 17, 100):
    divide(40, at)


def odd_ones(n):
    out = []
    last = 0.0
    for i in range(n):
        if i % 3 == 0:
            continue
        v = i * 0.25
        while v < 30.0:
            v = v * 1.5 + 0.1
            if v > 20.0 and i % 2:
                break
        if i == 47:
            break
        out.append(round(v, 6))
        last = v
    return out[:4], len(out), last, i


for n in (0, 1, 2, 5, 16, 33, 60):
    print(n, odd_ones(n) if n else None)


def roots(xs, least):
    out = []
    for i in range(len(xs)):
        t = xs[i]
        n = 0
        while t > least:
            t = sqrt(t) - 0.1
            n += 1
        out.append(n)
    return out


xs = [0.7 * i for i in range(50)]
print(roots(xs, 1.0))
try:
    print(roots(xs, -1.0))
except ValueError as e:
    print("ValueError")


def nested(n):
    total = 0
    for i in range(n):
        s = 0
        for a in range(1, 12):
            b = a + i % 7
            while b > 0:
                b -= 3
                if (a + b) % 5 == 0:
                    continue
                s += b * a
                if s > 500:
                    break
            if s < -200:
                break
        total += s
    return total, s, b


print(nested(70), nested(16), nested(3))


# a loop in a loop reads at its beginning what the round before has left in its variables, also in lanes that were not in it at that time
def again(size, q, rounds):
    out = []
    for x in range(size):
        v = x * 0.1
        k = q
        for _ in range(rounds):
            n = 0
            while k != x // 2 and n < 10:
                n += 1
                k = 3
                v = 0.5
            if v > 90.0:
                break
        out.append(v)
    return out


print(again(16, 1, 3))
print(again(35, 2, 2)[-9:])
