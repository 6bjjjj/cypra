# Lists in the fields of a struct variable: their address is read once in front of a loop (cgen/nest.rs in_struct), unless something in the loop changes
# the struct or the length of such a list. The last function of each kind does.
struct Pair:
    a: u16
    b: u16
struct Tables:
    pairs: list[Pair]
    flat: list[u8]
    deep: list[list[int]]
    def swap(self, other: list[u8]): self.flat = other
def reads(t: Tables, marks: list[u8], n: int) -> int:
    s = 0
    for i in range(n):
        p = t.pairs[i % 7]
        for k in (p.a, p.b):
            marks[k] = marks[k] ^ t.flat[(i + int(k)) % 50]
            s += int(marks[k]) + t.deep[int(k) % 5][i % 3]
    return s
def same_list(t: Tables, n: int) -> int:                      # the bytes that are stored are those of the table itself
    s = 0
    for i in range(n):
        t.flat[(i * 7) % 50] = t.flat[i % 50] ^ u8(i % 251)
        s = s * 3 % 1000003 + int(t.flat[(i * 3) % 50])
    return s
def grows(t: Tables, n: int) -> int:                          # the list moves in the loop
    s = 0
    for i in range(n):
        t.flat.append(u8(i % 256))
        s += int(t.flat[len(t.flat) - 1]) + int(t.flat[i])
    return s
def push(xs: list[u8], x: u8): xs.append(x)
def grows_far(t: Tables, n: int) -> int:                      # ... by way of another name, in a call
    ys = t.flat
    s = 0
    for i in range(n):
        push(ys, u8(i % 200))
        s += int(t.flat[-1]) + int(t.flat[i // 2])
    return s
def replaced(t: Tables, n: int) -> int:                       # the field gets another list
    u = t
    s = 0
    for i in range(n):
        if i % 10 == 9: u.flat = [u8(i % 256)] * 60
        s += int(u.flat[i % 50])
        if i % 25 == 24: u.swap([u8(1)] * 55)
        s += int(u.flat[i % 50])
        if i % 31 == 30: u = t
        s += int(u.flat[i % 50])
    return s
def never(t: Tables, n: int) -> str:                          # the error comes in the same round
    s = 0
    i = 0
    try:
        for i in range(n):
            if i > 5: s += int(t.pairs[i].a)
    except IndexError:
        return f"index {i} {s}"
    return f"fine {i} {s}"
def make() -> Tables:
    return Tables([Pair(u16(i * 3), u16(i + 40)) for i in range(7)], [u8(i * 5) for i in range(50)], [[i, i * 10, i * 100] for i in range(5)])
def main():
    t = make()
    marks: list[u8] = [0] * 64
    print(reads(t, marks, 1000), sum(int(x) for x in marks), reads(t, t.flat + marks, 300))
    print(same_list(t, 500), sum(int(x) for x in t.flat))
    print(grows(t, 5000), len(t.flat), grows_far(t, 7000), len(t.flat))
    print(replaced(make(), 400), never(t, 3), never(t, 6), never(t, 7), never(t, 8), never(t, 50))
    empty = Tables([], [], [])
    print(never(empty, 6), never(empty, 7))
