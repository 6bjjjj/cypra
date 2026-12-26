# A name that was used in a finished block and starts again in another one with a value that also fits its old type
def f(xs: list[u32], n: int):
    for y in range(n):
        for j in range(n):
            v = xs[j]
            print(v)
    for y in range(n):
        a = y * 0.5
        v = 0
        if a > 0: v = int(a * 10) << 24
        print(v)
f([u32(7), u32(8)], 2)

def g(xs: list[u8], big: bool) -> int:
    total = 0
    for v in xs: total += int(v)
    if big:
        v = 1
        while v < 1000: v = v * 3 + total
        total += v
    for v in xs:
        w = v
        total += int(w)
    w = 5
    if total > 3: w = total * 1000
    return w
print(g([u8(200), u8(100)], True), g([u8(1)], False))
print(g([], False))

for i in range(2):
    for b in b"az": c = b
    print(c)
for i in range(2):
    c = 0
    if i > 0: c = 70000 * i
    print(c)

# a u16 is not put into the int of a loop that has ended
def h(cells: list[u16]) -> int:
    n = 0
    for s in range(2): n += s
    for i in range(len(cells)):
        s = cells[i]
        if s -% 1 < 100: n += 1000
        s = 7
    return n
print(h([0, 5]))
