# x = (x * A + C) % M: values made ahead (cgen/congruent.rs), whatever else happens to x
IM = 139968
seed = 42
other = 7
steps = 0

def random() -> float:
    global seed
    seed = (seed * 3877 + 29573) % IM
    return seed / IM

def twist() -> int:
    global other
    other = (29573 + 3877 * other) % IM
    return other

def pure() -> int:
    global steps
    steps = (steps * 75) % 65537
    return steps

def reseed(s: int):
    global seed
    seed = s

class Dice:
    def __init__(self, start: int):
        self.state = start
        self.rolls = 0
    def roll(self) -> int:
        self.state = (self.state * 171 + 11213) % 53125
        self.rolls += 1
        return self.state % 6 + 1

def local(x: int, n: int) -> list[int]:
    out: list[int] = []
    for i in range(n):
        x = (x * 3877 + 29573) % IM
        out.append(x)
    return out

def changed(x: int, n: int) -> int:
    total = 0
    for i in range(n):
        x = (x * 3877 + 29573) % IM
        if i % 7 == 3:
            x += i
        if i % 101 == 50:
            x = -x
        if i % 211 == 100:
            x = x * 10 ** 9
        total = (total * 31 + x) % 1000003
    return total

def two(x: int, y: int, n: int) -> int:
    total = 0
    for i in range(n):
        x = (x * 5 + 3) % 1009
        y = (y * 5 + 3) % 1009
        if x == y:
            x = (x * 7 + 1) % 1009
        if i & 15 == 0:
            x, y = y, x
        total += x * i - y
    return total

def nested(x: int, rows: int, width: int) -> list[str]:
    lines = []
    for r in range(rows):
        lines.append("".join("acgt"[x % 4] for _ in range(width)) + str(x))
        for c in range(width):
            x = (x * 1366 + 150889) % 714025
            if x % 97 == 0:
                break
    return lines

def small_modulus(x: int) -> list[int]:
    out = []
    for i in range(200):
        x = (x * 2 + 1) % 3
        out.append(x)
    return out

def multiplied(x: int, n: int) -> int:
    s = 0
    while n > 0:
        x = x * 75 % 65537
        s ^= x
        n -= 1
    return s

def largest(x: int, n: int) -> int:
    s = 0
    for _ in range(n):
        x = (x * 16777213 + 16777214) % 16777215
        s = (s * 3 + x) % 1000000007
    return s

def recursive(x: int, depth: int) -> int:
    s = 0
    for i in range(5):
        x = (x * 3877 + 29573) % IM
        s += x
        if depth and i == 2:
            s += recursive(x, depth - 1)
    return s

def stream(x: int):
    while True:
        x = (x * 3877 + 29573) % IM
        yield x

def failing(x: int, n: int) -> int:
    for i in range(n):
        try:
            x = (x * 3877 + 29573) % IM
            if x % 5 == 0:
                raise ValueError(str(x))
        except ValueError as e:
            x = int(str(e)) + 1
    return x

def set_anew(x: int, k: int, r: int, to: int) -> list[int]:
    out = []
    for i in range(k + r):
        if i >= k:
            x = to
        x = (x * 3877 + 29573) % IM
        out.append(x)
    return out

def set_anew_product(x: int, k: int, r: int, to: int) -> list[int]:
    out = []
    for i in range(k + r):
        if i >= k:
            x = to
        x = x * 75 % 65537
        out.append(x)
    return out

def deep(x: int, d: int) -> int:
    if d == 0:
        return x
    for i in range(3):
        x = (x * 3877 + 29573) % IM
    y = deep(x, d - 1)
    for i in range(90):
        x = (x * 3877 + 29573) % IM
    return (x * 3 + y) % 1000003

print([random() for _ in range(5)], sum(random() for _ in range(1000)))
for start in (0, 1, 41, 139967, 139968, 139969, -1, -5, 2 ** 31, 2 ** 32 - 1, 2 ** 32, 2 ** 40 + 3, -2 ** 45):
    reseed(start)
    print(start, random(), random(), seed, local(start, 3), changed(start, 700), two(start, 5, 300))
for k in range(300):
    reseed(k)
    if (random() + random()) * IM != local(k, 2)[0] + local(k, 2)[1]:
        print("wrong", k)
print(twist(), twist(), sum(twist() + int(random() * IM) for _ in range(500)))
print(pure(), pure()); steps = 1; print([pure() for _ in range(70)][-3:]); steps = 65536; print(pure())
a, b = Dice(1), Dice(1)
print([a.roll() + b.roll() for _ in range(100)][-10:], a.state, b.state, a.rolls)
print([a.roll() for _ in range(200)][-10:], b.roll(), a.state)
print(local(42, 0), local(42, 1), local(42, 200)[-5:], sum(local(7, 100000)))
print(nested(5, 12, 9), small_modulus(1)[-4:], small_modulus(2)[-4:], small_modulus(0)[:4])
print(multiplied(1, 65536), multiplied(0, 10), multiplied(65537, 9), multiplied(-3, 100), largest(1, 1000), largest(16777214, 65), recursive(3, 6))
g, h = stream(1), stream(2)
print([next(g) * 3 - next(h) for _ in range(150)][-4:], failing(9, 1000))
x = 11
for i in range(130): x = (x * 3877 + 29573) % IM
print(x)
# the same start value again and again, at every place of the table and behind its end
wrong = 0
for k in range(400):
    for to in (0, 1, 5, 139967):
        if set_anew(42, k, 90, to)[k:] != [(to * 3877 + 29573) % IM] * 90: wrong += 1
        if set_anew_product(42, k, 90, to)[k:] != [to * 75 % 65537] * 90: wrong += 1
print("set anew", wrong, deep(1, 900))
