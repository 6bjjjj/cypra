# list of class instances, marks are references
from rng import xs_next, xs_mod
N = 4000000                              # BENCH_N

class Item:
    key: i32
    val: i32

def main():
    items: list[Item] = []
    marks: list[Item] = []               # the same objects as in items
    r: u64 = 12345
    for i in range(N):
        r = xs_next(r)
        e = Item(i32(xs_mod(r, 1000000)), i32(i % 97))
        items.append(e)
        if i % 64 == 0: marks.append(e)
    total = sum(it.key for it in items)
    mt = sum(m.val for m in marks)
    print(len(items))
    print(len(marks))
    print(total)
    print(mt)
main()
