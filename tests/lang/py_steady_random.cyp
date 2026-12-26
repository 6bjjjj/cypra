# Random loops with divisors that stay or change, and parts of lists that stay or change (made by a program; the first compiler with
# reciprocals failed here because it forgot that a loop changes its own variables)
class Box:
    def __init__(self, n: int, items: list[int]):
        self.n = n
        self.items = items
    def bump(self, k: int) -> int:
        self.n = (self.n + k) % 17
        self.items.append(k % 9)
        return self.n % 4
    def ticks(self, k: int):
        for i in range(k):
            yield i
            self.n += 1
            self.items[0] = i
counter = 5
def tick() -> int:
    global counter
    counter = (counter * 7 + 3) % 23
    return counter % 3
def wipe(xs: list[int]) -> int:
    xs[-1] = xs[0] + 1
    if len(xs) < 30: xs.append(4)
    return 2

def f0(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    c = ((d * b) // (e | 1)) % 1009
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f1(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    d = wipe(xs)
    for c in box.items[a % 5:b % 6]:
        b = tick()
        total = (total * 5 + a + c) % 1000003
        if total % 7 == 3: break
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f2(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    e = ((counter // (d | 1)) - len(xs)) % 1009
    for b in reversed(ys[a % 5:-1]):
        if len(xs) < 20: ys.append(c % 9)
        for e in box.items[a % 5:b % 6]:
            k3_274 = 0
            while k3_274 < 4 and (e // (len(box.items)) if (len(box.items)) != 0 else 17) != 77:
                k3_274 += 1
                e = ((b // (b) if (b) != 0 else d) * d) % 1009
                total = (total + sum(xs[-2:3]) + ((b // (counter) if (counter) != 0 else c) + c)) % 1000003
                a = ((a - b) - e) % 1009
                total = (total * 5 + ((e % (34) if (34) != 0 else b) + len(xs)) + e) % 1000003
            total = (total * 5 + ((d + xs[0]) // (len(xs)) if (len(xs)) != 0 else e) + e) % 1000003
        c = ((b // (b) if (b) != 0 else d) // (c) if (c) != 0 else c) % 1009
        total = (total * 5 + c + b) % 1000003
    if d > d:
        for d in range(4):
            for a in range(tick() + 2):
                e = ((b // (len(box.items)) if (len(box.items)) != 0 else b) // (d | 1)) % 1009
                total = (total * 5 + ((e + e) % (len(box.items)) if (len(box.items)) != 0 else b) + a) % 1000003
            for a in pair:
                box.items[a % 2] = a % 50
                a = b % 1009
                c = (len(xs) // (d) if (d) != 0 else box.n) % 1009
                total = (total * 5 + ((b + e) - xs[0]) + a) % 1000003
                if total % 7 == 3: break
            d = ((44 // (len(xs)) if (len(xs)) != 0 else d) // (c) if (c) != 0 else c) % 1009
            total = (total * 5 + (c % (b) if (b) != 0 else len(xs)) + d) % 1000003
        for e in xs[-2:]:
            for e in range(box.bump(2) + 1):
                k4_413 = 0
                while k4_413 < 4 and (xs[0] % (d | 1)) != 77:
                    k4_413 += 1
                    e = len(xs) % 1009
                    d = ((c % (b) if (b) != 0 else a) // (xs[0]) if (xs[0]) != 0 else a) % 1009
                    a = ((b % (b | 1)) - b) % 1009
                    total = (total * 5 + (46 % (a) if (a) != 0 else c) + b) % 1000003
                total = (total * 5 + ((-1 // (xs[0]) if (xs[0]) != 0 else xs[0]) % (c | 1)) + e) % 1000003
            for b in range(tick() + 2):
                total = (total * 3 + (a - b)) % 1000003
                d = wipe(ys)
                total = (total * 5 + 30 + b) % 1000003
            box.items[-1] = e % 50
            total = (total * 5 + ((c // (b) if (b) != 0 else e) * c) + e) % 1000003
        d = (d % (counter) if (counter) != 0 else c) % 1009
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f3(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    ys[-1] = (xs[0] // (d) if (d) != 0 else c) % 50
    xs[-1] = c % 50
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f4(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    for c in box.items[-2:4]:
        for c in box.ticks(3):
            if e > 41:
                c = ((len(xs) - a) + counter) % 1009
            a = ((box.n // (len(xs)) if (len(xs)) != 0 else e) // (box.n) if (box.n) != 0 else d) % 1009
            for b in ys[a % 5:-1]:
                b = ((b % (d | 1)) // (d) if (d) != 0 else d) % 1009
                total = (total * 5 + ((b // (41) if (41) != 0 else c) * 56) + b) % 1000003
            total = (total * 5 + (xs[0] // (d) if (d) != 0 else d) + c) % 1000003
        for c in range(4):
            c = e % 1009
            total = (total * 3 + ((c + -1) * a)) % 1000003
            total = (total * 5 + b + c) % 1000003
            if total % 7 == 3: break
        a = wipe(xs)
        total = (total * 5 + (a - d) + c) % 1000003
    box.items[0] = (a % (b | 1)) % 50
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f5(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    for c in xs[-2:b % 6]:
        c = (3 * e) % 1009
        if len(xs) < 20: ys.append(d % 9)
        total = (total * 5 + d + c) % 1000003
        if total % 7 == 3: break
    b = tick()
    e = a % 1009
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f6(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    d = ((e * b) // (d) if (d) != 0 else c) % 1009
    for b, c in zip(box.items[-2:-1], ys[0:]):
        for a in xs[-2:]:
            e = ((e - xs[0]) % (counter) if (counter) != 0 else b) % 1009
            if 15 > e:
                e = (e // (e) if (e) != 0 else b) % 1009
            total = (total * 5 + ((xs[0] % (len(box.items)) if (len(box.items)) != 0 else e) + b) + a) % 1000003
        if xs[0] > c:
            xs[a % 2] = b % 50
            if len(box.items) > b:
                b = len(box.items) % 1009
                d = ((c % (b) if (b) != 0 else a) // (d | 1)) % 1009
                c = counter % 1009
        total = (total * 5 + ((c + a) * -6) + b) % 1000003
        if total % 7 == 3: break
    for e in xs[:4]:
        a = (len(box.items) % (b) if (b) != 0 else 25) % 1009
        e = ((d + counter) % (e | 1)) % 1009
        if b > len(box.items):
            e = ((len(box.items) // (len(box.items)) if (len(box.items)) != 0 else a) * a) % 1009
            if e > b:
                b = wipe(ys)
            c = c % 1009
        total = (total * 5 + d + e) % 1000003
        if total % 7 == 3: break
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f7(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    c = (len(xs) - e) % 1009
    b = (xs[0] % (xs[0]) if (xs[0]) != 0 else counter) % 1009
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f8(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    b = ((xs[0] // (xs[0]) if (xs[0]) != 0 else d) // (a | 1)) % 1009
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f9(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    if e > -6:
        c = counter % 1009
        if len(xs) < 20: ys.append(e % 9)
        for e, b in zip(ys[a % 5:-1], box.items[a % 5:]):
            for e in range(4):
                for c in xs[0:-1]:
                    b = ((len(box.items) // (box.n) if (box.n) != 0 else e) // (d | 1)) % 1009
                    total = (total * 5 + ((counter + box.n) - a) + c) % 1000003
                total = (total * 5 + (len(xs) * xs[0]) + e) % 1000003
            if e > e:
                for d in ys[0:]:
                    b = a % 1009
                    d = ((c * b) // (c) if (c) != 0 else a) % 1009
                    e = ((c - d) // (a) if (a) != 0 else counter) % 1009
                    total = (total * 5 + (14 // (b | 1)) + d) % 1000003
                    if total % 7 == 3: break
                b = ((a * d) % (b) if (b) != 0 else len(xs)) % 1009
                d = c % 1009
            d = ((e // (b) if (b) != 0 else a) * xs[0]) % 1009
            total = (total * 5 + (xs[0] * e) + e) % 1000003
    for a, c in zip(xs[1:3], ys[-2:]):
        a = ((counter // (b | 1)) * a) % 1009
        total = (total * 5 + ((b // (c | 1)) % (e) if (e) != 0 else d) + a) % 1000003
        if total % 7 == 3: break
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f10(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    k1_971 = 0
    while k1_971 < 4 and (e % (c) if (c) != 0 else box.n) != 77:
        k1_971 += 1
        for a in range(box.bump(2) + 1):
            for b in box.items[0:]:
                d = d % 1009
                total = (total * 5 + ((a + c) // (box.n) if (box.n) != 0 else c) + b) % 1000003
            for b in range(box.bump(2) + 1):
                total = (total * 3 + counter) % 1000003
                total = (total * 5 + ((a + a) % (c | 1)) + b) % 1000003
            total = (total * 5 + ((b // (len(box.items)) if (len(box.items)) != 0 else box.n) + a) + a) % 1000003
        total = (total * 5 + c + b) % 1000003
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f11(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    d = ((len(xs) * len(box.items)) * xs[0]) % 1009
    if len(xs) < 20: ys.append(e % 9)
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f12(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    a = xs[0] % 1009
    for e in xs[-2:3]:
        k2_129 = 0
        while k2_129 < 4 and (len(xs) - c) != 77:
            k2_129 += 1
            for a in box.ticks(3):
                b = len(box.items) % 1009
                d = wipe(xs)
                b = (c * d) % 1009
                total = (total * 5 + (len(xs) % (b) if (b) != 0 else b) + a) % 1000003
            for b in xs[a % 5:]:
                d = d % 1009
                c = a % 1009
                total = (total * 5 + ((c // (b) if (b) != 0 else e) // (a) if (a) != 0 else 59) + b) % 1000003
            total = (total * 5 + ((d % (c) if (c) != 0 else a) * a) + d) % 1000003
        e = d % 1009
        total = (total * 5 + len(box.items) + e) % 1000003
        if total % 7 == 3: break
    b = ((d * c) // (b) if (b) != 0 else a) % 1009
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f13(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    for a in range(tick() + 2):
        c = (c // (counter) if (counter) != 0 else b) % 1009
        c = e % 1009
        for c in xs[:-1]:
            if len(xs) < 20: ys.append(b % 9)
            e = ((a // (e) if (e) != 0 else e) % (a) if (a) != 0 else 15) % 1009
            total = (total * 5 + (d // (box.n) if (box.n) != 0 else c) + c) % 1000003
        total = (total * 5 + ((a // (b) if (b) != 0 else c) % (a | 1)) + a) % 1000003
        if total % 7 == 3: break
    total = (total * 3 + ((a % (b | 1)) % (c | 1))) % 1000003
    if len(xs) < 20: ys.append(e % 9)
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f14(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    for c in box.ticks(3):
        for a in range(4):
            for e in box.items[:3]:
                total = (total + sum(xs[-2:]) + ((26 * d) + box.n)) % 1000003
                e = ((5 // (a | 1)) - b) % 1009
                total = (total * 5 + ((len(box.items) // (len(xs)) if (len(xs)) != 0 else e) // (b | 1)) + e) % 1000003
            a = ((len(box.items) - e) % (a | 1)) % 1009
            for b in ys[1:b % 6]:
                d = ((e + a) % (d) if (d) != 0 else b) % 1009
                total = (total + sum(xs[a % 5:b % 6]) + b) % 1000003
                total = (total + sum(box.items[a % 5:b % 6]) + ((d % (a) if (a) != 0 else d) - box.n)) % 1000003
                total = (total * 5 + ((c - box.n) % (b | 1)) + b) % 1000003
            total = (total * 5 + b + a) % 1000003
            if total % 7 == 3: break
        total = (total * 5 + ((len(box.items) // (box.n) if (box.n) != 0 else c) // (c | 1)) + c) % 1000003
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f15(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    for b in xs[-2:4]:
        for a in box.ticks(3):
            for e, c in zip(ys[a % 5:], xs[:]):
                total = (total + sum(box.items[1:]) + (e % (e) if (e) != 0 else d)) % 1000003
                c = ((len(xs) // (len(xs)) if (len(xs)) != 0 else e) % (box.n) if (box.n) != 0 else len(box.items)) % 1009
                total = (total * 3 + ((a * counter) % (a | 1))) % 1000003
                total = (total * 5 + a + e) % 1000003
            for c in reversed(box.items[a % 5:3]):
                total = (total + sum(ys[0:b % 6]) + a) % 1000003
                total = (total + sum(xs[1:]) + b) % 1000003
                total = (total * 5 + ((a // (d) if (d) != 0 else len(xs)) // (e) if (e) != 0 else b) + c) % 1000003
            total = (total * 5 + ((e - xs[0]) // (e | 1)) + a) % 1000003
        total = (total * 3 + ((17 % (a) if (a) != 0 else e) * b)) % 1000003
        d = box.bump(d)
        total = (total * 5 + a + b) % 1000003
    for a in reversed(ys[:4]):
        xs[0] = 29 % 50
        for e, c in zip(ys[-2:3], ys[a % 5:]):
            total = (total * 3 + ((d // (a | 1)) % (e | 1))) % 1000003
            k3_593 = 0
            while k3_593 < 4 and (d % (e) if (e) != 0 else c) != 77:
                k3_593 += 1
                total = (total + sum(xs[:4]) + ((len(xs) % (c | 1)) + a)) % 1000003
                total = (total * 5 + ((len(xs) * a) % (d) if (d) != 0 else c) + e) % 1000003
                if total % 7 == 3: break
            c = (b // (b | 1)) % 1009
            total = (total * 5 + counter + e) % 1000003
        c = ((d - a) % (e) if (e) != 0 else c) % 1009
        total = (total * 5 + ((e // (d | 1)) - xs[0]) + a) % 1000003
    for e in box.items[:3]:
        for d in box.items[a % 5:b % 6]:
            d = ((c // (len(xs)) if (len(xs)) != 0 else d) + len(box.items)) % 1009
            total = (total * 5 + (e // (a | 1)) + d) % 1000003
            if total % 7 == 3: break
        total = (total * 3 + (e // (a) if (a) != 0 else a)) % 1000003
        for a in box.ticks(3):
            b = ((box.n * e) + b) % 1009
            total = (total * 5 + (c % (b) if (b) != 0 else e) + a) % 1000003
        total = (total * 5 + (c + a) + e) % 1000003
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f16(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    d = box.n % 1009
    if c > c:
        for a in range(4):
            if e > e:
                for a in ys[:]:
                    a = (counter + e) % 1009
                    e = e % 1009
                    b = a % 1009
                    total = (total * 5 + ((30 + a) // (c) if (c) != 0 else box.n) + a) % 1000003
                for c in xs[-2:3]:
                    d = (counter // (28) if (28) != 0 else counter) % 1009
                    total = (total * 5 + (d % (b | 1)) + c) % 1000003
                k4_417 = 0
                while k4_417 < 4 and (31 % (e) if (e) != 0 else c) != 77:
                    k4_417 += 1
                    d = len(box.items) % 1009
                    c = ((xs[0] * e) * a) % 1009
                    d = ((c % (e) if (e) != 0 else b) - 27) % 1009
                    total = (total * 5 + (c + d) + c) % 1000003
            for c in box.items[a % 5:b % 6]:
                for c in xs[1:-1]:
                    a = (xs[0] % (xs[0]) if (xs[0]) != 0 else box.n) % 1009
                    total = (total * 5 + ((d % (len(xs)) if (len(xs)) != 0 else box.n) % (c | 1)) + c) % 1000003
                b = ((d // (e) if (e) != 0 else d) // (e | 1)) % 1009
                e = box.bump(e)
                total = (total * 5 + ((a // (b) if (b) != 0 else e) % (d | 1)) + c) % 1000003
            total = (total * 5 + ((b - b) // (b | 1)) + a) % 1000003
        e = ((len(xs) % (e) if (e) != 0 else c) * e) % 1009
        k2_381 = 0
        while k2_381 < 4 and (len(box.items) % (e | 1)) != 77:
            k2_381 += 1
            for b, c in zip(box.items[a % 5:b % 6], xs[0:]):
                total = (total * 3 + (len(box.items) % (b | 1))) % 1000003
                total = (total * 5 + c + b) % 1000003
            total = (total * 5 + counter + a) % 1000003
    ys[-1] = a % 50
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f17(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    for e in range(5):
        for b in range(box.bump(2) + 1):
            total = (total * 3 + ((e % (e | 1)) - counter)) % 1000003
            if e > xs[0]:
                total = (total * 3 + ((e + b) % (b | 1))) % 1000003
                for c in box.ticks(3):
                    e = (a % (e) if (e) != 0 else counter) % 1009
                    c = a % 1009
                    c = len(xs) % 1009
                    total = (total * 5 + 38 + c) % 1000003
                    if total % 7 == 3: break
            total = (total * 5 + ((c // (c) if (c) != 0 else a) % (a) if (a) != 0 else c) + b) % 1000003
            if total % 7 == 3: break
        for c in (3, 5, 8):
            total = (total * 3 + ((b // (c | 1)) - len(xs))) % 1000003
            for a in range(5):
                a = 22 % 1009
                b = b % 1009
                total = (total * 5 + ((b % (c | 1)) + 51) + a) % 1000003
            for b in range(4):
                b = ((d % (e | 1)) + a) % 1009
                total = (total * 5 + (len(xs) % (a) if (a) != 0 else xs[0]) + b) % 1000003
            total = (total * 5 + d + c) % 1000003
        total = (total * 5 + ((box.n // (c | 1)) * len(box.items)) + e) % 1000003
    for c in reversed(ys[-2:4]):
        for d in reversed(box.items[1:]):
            for c in range(4):
                b = len(box.items) % 1009
                total = (total + sum(ys[1:b % 6]) + (box.n % (c) if (c) != 0 else c)) % 1000003
                total = (total * 5 + ((58 * counter) % (e | 1)) + c) % 1000003
            e = counter % 1009
            total = (total * 5 + c + d) % 1000003
        total = (total * 5 + ((d - b) * c) + c) % 1000003
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f18(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    e = wipe(xs)
    e = ((box.n % (b | 1)) - e) % 1009
    for e in range(tick() + 2):
        for b in ys[a % 5:4]:
            for c in box.items[:b % 6]:
                a = ((b * -5) - counter) % 1009
                ys[a % 2] = (box.n - b) % 50
                total = (total * 5 + ((d * e) - e) + c) % 1000003
            d = ((b % (e | 1)) // (c) if (c) != 0 else c) % 1009
            for c in reversed(ys[1:b % 6]):
                c = c % 1009
                total = (total + sum(ys[-2:b % 6]) + (10 * c)) % 1000003
                total = (total * 5 + (c % (c) if (c) != 0 else 21) + c) % 1000003
            total = (total * 5 + ((box.n % (len(box.items)) if (len(box.items)) != 0 else d) * a) + b) % 1000003
        total = (total * 3 + (b - b)) % 1000003
        total = (total * 3 + d) % 1000003
        total = (total * 5 + ((c // (b | 1)) // (b) if (b) != 0 else counter) + e) % 1000003
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def f19(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:
    c, d, e, total = 3, 7, 11, 1
    pair = (a, 4, b)
    d = ((box.n % (a) if (a) != 0 else b) % (xs[0]) if (xs[0]) != 0 else a) % 1009
    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003

def run(name: str, f, a: int, b: int):
    xs = [a, b, 5, 8, 13]
    try: print(name, f(a, b, xs, xs if a % 2 else [1, 2, 3, 4], Box(b, xs if b % 3 == 0 else [6, 7])), xs)
    except (ZeroDivisionError, IndexError, ValueError) as e: print(name, 'raises', xs)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f0', f0, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f1', f1, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f2', f2, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f3', f3, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f4', f4, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f5', f5, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f6', f6, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f7', f7, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f8', f8, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f9', f9, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f10', f10, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f11', f11, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f12', f12, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f13', f13, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f14', f14, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f15', f15, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f16', f16, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f17', f17, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f18', f18, a, b)
for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f19', f19, a, b)
