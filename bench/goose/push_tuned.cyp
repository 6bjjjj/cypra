# structs, exact reserve, marks are u32 indices
from rng import xs_next, xs_mod
N = 4000000                              # BENCH_N

struct Item:
    key: i32
    val: i32

def main():
    items: list[Item] = []
    items.reserve(N)
    marks: list[u32] = []
    r: u64 = 12345
    for i in range(N):
        r = xs_next(r)
        items.append(Item(i32(xs_mod(r, 1000000)), i32(i % 97)))
        if i % 64 == 0: marks.append(u32(len(items) - 1))
    total, mt = 0, 0
    for it in items: total +%= it.key    # no overflow test, like the sums of the other languages
    for m in marks: mt +%= items[m].val
    print(len(items))
    print(len(marks))
    print(total)
    print(mt)
main()
