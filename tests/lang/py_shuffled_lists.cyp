# A random program that shuffles local lists. With gcc 16.2 -O3 it lost the end of [38] * 40, see tests/lang/py_clamped.cyp

log: list[int] = []
class Item:
    def __init__(self, v: int): self.v = v
def push(xs: list[int], n: int):
    for i in range(n): xs.append(i * n)
def drop(xs: list[int]) -> int:
    return xs.pop() if xs else -1
def look(xs: list[int]) -> int: return sum(xs) * 3 + len(xs)
def double(xs: list[int]) -> list[int]: return [x * 2 for x in xs]
def same(xs: list[int]) -> list[int]: return xs
def boom(n: int) -> int:
    if n % 4 == 1: raise ValueError(str(n))
    return n
def noise(n: int) -> int: return len("".join([str(i) for i in range(n)]))

def f0(z: list[int]) -> list[int]:
    a = [1, 2, 3]
    b: list[int] = []
    c = [17] * 9
    t = 0
    s = ['u', 'vw']
    o: list[Item] = []
    rows: list[list[int]] = []
    rows.append(a[:3])
    b.append(len(b))
    c.clear()
    for k1 in range(3):
        t += k1
        rows.append(b[:3])
        a.insert(5, 21)
        for x2 in b[:9]:
            if len(b) > 60: break
            t ^= x2
            t += 2
            print(c[:12], len(c))
            t += int(c == c)
        o = [Item(x) for x in a[:30] if x > 2]
    c.reverse()
    c.insert(0, -8)
    n3 = 0
    while b and n3 < 6:
        n3 += 1
        t += b.pop()
        s = [str(x) for x in b]
        c = [x + 4 for x in b]
        if c: c[0] = -3
    del c[2:9]
    n4 = 0
    while b and n4 < 6:
        n4 += 1
        t += b.pop()
        a.extend(c[:20])
        b.append(1)
    push(c, 14)
    n5 = 0
    while a and n5 < 6:
        n5 += 1
        t += a.pop()
        b.append(len(b))
        t += int(a == b)
        for x6, y6 in zip(a, c):
            if x6 > 30 and y6 > 30: break
            if len(a) > 60: break
            t ^= x6
            for x7 in b:
                if len(b) > 60: break
                b.reverse()
            rows.append(c[:3])
    a.append(5)
    t += noise(27)
    print(a[:12], len(a))
    print(t, a[:15], b[:15], c[:15], len(a), len(b), len(c), len(s), [i.v for i in o][:9], rows[:4])
    return a + b
def f1(z: list[int]) -> list[int]:
    a = [1, 2, 3]
    b: list[int] = []
    c = [16] * 9
    t = 0
    s = ['u', 'vw']
    o: list[Item] = []
    rows: list[list[int]] = []
    t -= 1
    a = list(a)
    del b[3:5]
    for x1 in c[:9]:
        if len(c) > 60: break
        t ^= x1
        for i2, x2 in enumerate(b):
            if i2 > 7: break
            t ^= x2
            s = s[1:] + ['q']
            a = [*c, 18]
            t += drop(b)
    a.extend(b[:20])
    for x3, y3 in zip(c, c):
        if x3 > 30 and y3 > 30: break
        if len(c) > 60: break
        t ^= x3
        o = [Item(x) for x in a[:30] if x > 2]
        o = [Item(x) for x in c[:30] if x > 2]
    if a: a[0] = 8
    print(t, a[:15], b[:15], c[:15], len(a), len(b), len(c), len(s), [i.v for i in o][:9], rows[:4])
    return b
def f2(z: list[int]) -> list[int]:
    a = [1, 2, 3]
    b: list[int] = []
    c = [9] * 4
    t = 0
    s = ['u', 'vw']
    o: list[Item] = []
    rows: list[list[int]] = []
    t += 1
    for x1, y1 in zip(b, a):
        if x1 > 30 and y1 > 30: break
        if len(b) > 60: break
        t += x1
        c.insert(2, 35)
        t += noise(12)
    for k2 in range(2):
        t += k2
        print(','.join(s)[:60])
    c.extend(a[:20])
    for i3, x3 in enumerate(a):
        if i3 > 7: break
        t += x3
        a = [38] * 40
        for k4 in range(6):
            t ^= k4
            b += b[::-1]
            c.append(len(a))
        for x5 in b:
            if len(b) > 60: break
            t += x5
            s = s[1:] + ['q']
            c.append(len(c))
            c[1:3] = a[:4]
        o.append(Item(37))
    print(','.join(s)[:60])
    n6 = 0
    while a and n6 < 6:
        n6 += 1
        t += a.pop()
        push(c, 2)
        break
    del c[2:4]
    b = b[::-1]
    t += sum(i.v for i in o)
    if len(a) > 90: a = a[:50]
    try:
        for k8 in range(5):
            t ^= k8
            t += int(c == b)
            b.reverse()
            for x9 in a:
                if len(a) > 60: break
                c = [*c, 35]
                if a: a[-1] = 6
                c = [*a, 35]
                c = [5] * 12
        a += [8, len(a)]
        a.append(18)
        b.insert(2, 12)
        t += boom(len(c))
    except ValueError:
        c[1:3] = a[:4]
        s = [str(x) for x in a]
        a = []
    finally:
        b.reverse()
        for x10 in c:
            if len(c) > 60: break
            t += x10
            if len(b) > 90: b = b[:50]
            t += look(b)
            for x11, y11 in zip(c, b):
                if x11 > 30 and y11 > 30: break
                if len(c) > 60: break
                c += [14, len(c)]
                rows.append(c[:3])
                if 18 in a: t += 1
            for x12, y12 in zip(a, b):
                if x12 > 30 and y12 > 30: break
                if len(a) > 60: break
                s = s[1:] + ['q']
                s.append('x' * 6)
                break
                c = [boom(x) for x in b]
        t += noise(1)
    print(t, a[:15], b[:15], c[:15], len(a), len(b), len(c), len(s), [i.v for i in o][:9], rows[:4])
    return a + b
def f3(z: list[int]) -> list[int]:
    a = [1, 2, 3]
    b: list[int] = []
    c = [37] * 7
    t = 0
    s = ['u', 'vw']
    o: list[Item] = []
    rows: list[list[int]] = []
    for x1 in b:
        if len(b) > 60: break
        t += x1
        for x2 in b:
            if len(b) > 60: break
            t += x2
            c.append(-9)
            c = double(a)
            a = c[::-1]
            push(c, 9)
        push(b, 21)
        try:
            for x4, y4 in zip(c, a):
                if x4 > 30 and y4 > 30: break
                if len(c) > 60: break
                t += x4
                o = [Item(x) for x in b[:30] if x > 2]
            try:
                s = [str(x) for x in c]
                c.extend(a[:20])
                t += boom(len(a))
            except ValueError:
                c = sorted(c)
            del b[2:6]
            a = [*a, 18]
            t += boom(len(b))
        except ValueError:
            o.append(Item(26))
            t += sum(i.v for i in o)
            for x6 in c:
                if len(c) > 60: break
                t ^= x6
                c.clear()
                b = [x + 36 for x in b]
            c = [-2, -4, 33, 16]
        del a[3:4]
    a = b[::-1]
    for k7 in range(2):
        t ^= k7
        c += [30, len(c)]
    for i8, x8 in enumerate(b):
        if i8 > 7: break
        t += x8
        print(b[:12], len(b))
        t += sum(i.v for i in o)
        continue
        try:
            b.clear()
            t += boom(len(c))
        except ValueError:
            if b: b[0] = 37
            c.extend(a[:20])
            s = [str(x) for x in a]
            t += look(b)
    for x10 in b[:9]:
        if len(b) > 60: break
        t ^= x10
        n11 = 0
        while a and n11 < 6:
            n11 += 1
            t += a.pop()
            try:
                continue
                c.insert(-2, 16)
                t += int(b == c)
                t += boom(len(c))
            except ValueError:
                o = [Item(x) for x in c[:30] if x > 2]
                b += [3] * 5
                s = s[1:] + ['q']
                a = b[3:]
            for x13 in c:
                if len(c) > 60: break
                t += look(a)
                t += sum(i.v for i in o)
                a += [12, len(a)]
            t += drop(c)
    print(t, a[:15], b[:15], c[:15], len(a), len(b), len(c), len(s), [i.v for i in o][:9], rows[:4])
    return a + b
def main():
    z = [3, 1, 4, 1, 5]
    for k in range(3):
        try: z = f0(z)[:40]
        except ValueError as e: print('failed', e)
        except IndexError: print('index')
        try: z = f1(z)[:40]
        except ValueError as e: print('failed', e)
        except IndexError: print('index')
        try: z = f2(z)[:40]
        except ValueError as e: print('failed', e)
        except IndexError: print('index')
        try: z = f3(z)[:40]
        except ValueError as e: print('failed', e)
        except IndexError: print('index')
        print(z[:20])
main()
