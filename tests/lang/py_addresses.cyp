# Address and length of a list are read once in front of a loop, unless something in the loop may change them: behind conditions, in fields, in inner loops.
class Work:
    def __init__(self, n: int):
        self.look = [i * 3 + 1 for i in range(16)]
        self.face = [0] * n
        self.names = [f"n{i}" for i in range(n)]
        self.count = 0
        self.other = self.look
    def swap(self): self.look, self.other = [i * 5 for i in range(20)], self.look
    def push(self, k: int):
        self.face.append(k)
        self.count += 1

class Early:
    def __init__(self, n: int):
        k = 0
        self.items = [k + i for i in range(5)]
        for i in range(5):
            if n > 0: k += self.items[i]
        self.k = k

class Dead:
    items: list[int]
    look: list[int]
    def __init__(self, n: int):
        self.look = [2, 3, 4]
        k = 0
        for i in range(n):                  # names a list that is not there yet, but never reads it
            k += self.look[i % 3]
            if k > 100: break
            continue
            k += self.items[i]
        self.k = k + self.go(n)
        self.items = [1, 2, 3]
    def go(self, n: int) -> int:
        k = 0
        while k < n:
            k += self.look[k % 3]
            continue
            k += self.items[k]
        return k

def bits(w: Work, rows: list[int]) -> int:
    n = 0
    for y in range(len(rows)):
        m = rows[y]
        while m != 0:
            x = m & 15
            m >>= 4
            k = w.look[x]
            w.face[(y * 16 + x) % len(w.face)] = k
            n += k
    return n
def replaced(w: Work, rows: list[int]) -> int:
    n = 0
    for y in rows:
        if y % 5 == 0: w.swap()
        n = n * 3 + w.look[y % 16] & 0xFFFFFF
        if y % 7 == 3: w.look = [y + i for i in range(16)]
        while y > 9:
            y //= 2
            n += w.look[y & 15] + len(w.look)
    return n
def longer(w: Work, xs: list[int]) -> int:
    n = 0
    for i in range(12):
        if xs[i % len(xs)] % 2: w.push(i)
        if i < len(w.face): n += w.face[i] * i
        if i % 4 == 3: xs.append(n % 10)
        n += w.face[-1] + xs[-1]
    return n
def same(a: list[int], b: list[int], w: Work) -> list[int]:
    # a may be b, and may be the list in the object
    for i in range(6):
        if i & 1: a.append(b[i] + w.face[i])
        if b[i] > 3: b[i] -= len(a) - len(b)
    return a + [len(w.face), len(b)]
def texts(w: Work, xs: list[int]) -> str:
    s = ""
    for i in xs:
        if i % 3: s += w.names[i % len(w.names)]
        else: w.names[i % len(w.names)] = s[-3:] + str(i)
    return s
def nested(a: list[int], b: list[int], c: list[int], n: int) -> int:
    t = 0
    for i in range(n):
        for j in range(n):
            if a[i] > j:
                for k in range(j):
                    if b[k] != i:
                        for m in range(k):
                            if c[m] > 1:
                                for q in range(m & 3): t += c[q] * b[m] + a[k]
                        c[j] = t % 11
    return t
def table(xs: list[int], k: int) -> list[int]:
    out = []
    for i in xs:
        a, b = i % 7, i % 5
        out.append([a, b, k, a * b][i & 3] + [2, 3, 5, 7][b % 4] + [k][0] + [i, a][-1])
    return out
def outside(xs: list[int], k: int) -> int:
    t = 0
    for i in range(3): t += [k, i, t][i + k]
    return t

w = Work(40)
rows = [i * 40503 & 0xFFFF for i in range(50)]
print(bits(w, rows), w.face, sep="\n")
print(replaced(w, rows), len(w.look))
print(longer(Work(5), [1, 2, 3]), longer(w, [4, 5]))
xs = [5, 1, 7, 3, 2, 9]
print(same(xs, xs, Work(6)), same(w.face, w.face, w)[-8:], same(xs[:6], w.face, w)[:9])
print(texts(w, list(range(60))), w.names[:9])
print(nested([9, 3, 7, 5, 8, 2, 6, 9, 1, 9], list(range(10)), [1, 2, 3, 4, 5, 6, 7, 8, 9, 0], 10))
print(table(list(range(30)), 4), Early(1).k, Early(0).k, Dead(9).k, Dead(9).items)
for k in (0, 1, -4):
    try: print(outside([1], k))
    except IndexError as e: print("IndexError", k)
