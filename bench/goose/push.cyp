# list of structs, marks are indices
from rng import xs_next, xs_mod
N = 4000000                              # BENCH_N

struct Item:
    key: i32
    val: i32

def main():
    items: list[Item] = []
    marks: list[int] = []                # an index stays right however far the list grows
    r: u64 = 12345
    for i in range(N):
        r = xs_next(r)
        items.append(Item(i32(xs_mod(r, 1000000)), i32(i % 97)))
        if i % 64 == 0: marks.append(len(items) - 1)
    total = sum(it.key for it in items)
    mt = sum(items[m].val for m in marks)
    print(len(items))
    print(len(marks))
    print(total)
    print(mt)
main()
