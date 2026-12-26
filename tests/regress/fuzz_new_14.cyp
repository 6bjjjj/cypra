# WRONG CODE, silent: everything after a 'for' loop (or a 'match') disappears when the last statement of its body is an 'if'
# that is decided at compile time (isinstance on a template parameter, if True) and ends with break / continue / return / raise.
# expected: after 1 | after 1 | not int, after a | 9 | gen [100] [] | match 2
# happens:  only "not int", "after a", "gen [] []" are printed: the rest of the function is dropped
# cause: check/stmts.rs:170 sets fx.static_dead; for-loop bodies and match arms do not reset it (block() does), so the
# statement list around the loop stops as well
def find(x, ys: list[int]):
    for y in ys:
        if isinstance(x, int): break
        print("not int")
    print("after", x)
find(1, [])
find(1, [2])
find("a", [2])
def first(x, ys: list[int]):
    r = 9
    for y in ys:
        if isinstance(x, int): continue
        r = y
    print(r)
first(1, [5])
def gen(x, ys: list[int]):
    for y in ys:
        if isinstance(x, int): return
        yield y
    yield 100
print("gen", list(gen(1, [])), list(gen(1, [1])))
def m(x, k: int):
    match k:
        case 1:
            if isinstance(x, int): return
        case _: pass
    print("match", k)
m(1, 2)
