def gen():
    try:
        yield 1
        yield 2
    finally:
        print("closed")
for x in gen():
    print(x)
    break
print("after")
def first():
    for x in gen():
        return x
print(first())
g = gen()
print(next(g))
g.close()
try:
    next(g)
except StopIteration:
    print("stopped")
def echo():
    while True:
        try:
            yield "ok"
        except ValueError as e:
            print("got", e)
it = echo()
print(next(it))
print(it.throw(ValueError("boom")))
def outer():
    yield 0
    yield from gen()
for x in outer():
    if x == 1: break
print("end")
h = gen()
h.close()
print("never started")
import os, tempfile
path = os.path.join(tempfile.gettempdir(), "cypra_t_lines.txt")
with open(path, "w") as f:
    f.write("one\ntwo\n")
def reader():
    with open(path) as f:
        for line in f:
            yield line.strip()
for line in reader():
    print(line)
    break
try:
    for x in gen():
        raise KeyError("k")
except KeyError as e:
    print("KeyError", e)
def show(*args, **kw):
    print(args, kw)
show(1, 2); show("a", x=1, y=2); show()
def total(*xs: int) -> int:
    return sum(xs)
print(total(1, 2, 3), total(*[4, 5]), total(*range(4)))
os.remove(path)
try:
    raise ValueError("x")
except (ValueError, KeyboardInterrupt) as e:
    print(e.args, repr(e))
