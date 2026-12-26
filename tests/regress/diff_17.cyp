# expected (Python): (2, 8) / bbb / 1 2   -- actual: rejected, "cannot tell the type of this value yet ... the optional value here is still unknown"
# `best = None` then `if best is None or v > best[1]` / `len(best)`: indexing or calling a still-unknown optional fails,
# although comparing it (`v > best`) is deferred and works. One of the most common Python idioms.
best = None
for i, v in enumerate([5, 3, 8]):
    if best is None or v > best[1]: best = (i, v)
print(best)
def longest(xs):
    b = None
    for x in xs:
        if b is None or len(x) > len(b): b = x
    return b
print(longest(["a", "bbb", "cc"]))
# callback parameter with default None: "a value of type ? cannot be called" when the default is used
def ap(x, f=None):
    if f is None: return x
    return f(x)
print(ap(1), ap(1, lambda v: v + 1))
