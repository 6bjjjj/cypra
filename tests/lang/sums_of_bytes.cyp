# cypra only: lists of small numbers that loops build
def bytes_(a: list[int]) -> list[u8]: return [u8(v % 256) for v in a]
def halves(a: list[f32]) -> list[f32]: return [v / 2 for v in a]
def quot(a: list[f32], b: list[f32]) -> list[f32]:
    out: list[f32] = []
    for x, y in zip(a, b): out.append(x / y)
    return out
def wide(a: list[u8]) -> list[int]: return [int(v) * 1000 for v in a]
def total(a: list[u8], b: list[i32]) -> int:
    s = 0
    for i in range(len(a)): s += int(a[i]) * int(b[i])
    return s
def narrow(a: list[int]) -> list[i32]: return [i32(v) for v in a]
for n in [5, 40, 300, 2000]:
    a = [(i * 7919) % 100003 for i in range(n)]
    b = bytes_(a)
    f = [f32(v % 1000) for v in a]
    print(b[-4:], halves(f)[-3:], quot(f, [f32(v % 7 + 1) for v in a])[-3:], sum(wide(b)), total(b, narrow(a)))
    try: print(quot(f, [f32(v % 7) for v in a])[-3:])
    except ZeroDivisionError: print("zero")
    try: print(narrow([v * 40000 for v in a])[-3:])
    except OverflowError: print("overflow")
