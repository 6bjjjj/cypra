# StopIteration that leaves a generator is a RuntimeError; inside of the generator, and in plain functions, it stays what it is.
log: list[str] = []
class Three:
    def __init__(self): self.n = 0
    def __iter__(self): return self
    def __next__(self) -> int:
        if self.n >= 3: raise StopIteration
        self.n += 1
        return self.n
def first(xs: list[int]) -> int: return next(iter(xs))
def stop(k: int):
    if k == 1: raise StopIteration()
    if k == 2: raise ValueError("two")
def pairs(xs: list[int]):
    it = iter(xs)
    while True: yield next(it), next(it)
def caught(xs: list[int]):
    it = iter(xs)
    while True:
        try: a = next(it)
        except StopIteration:
            yield -1
            return
        yield a
def closing(k: int):
    try:
        yield 1
        stop(k)
        yield 2
    finally: log.append(f"closed {k}")
def inner(k: int):
    yield 5
    stop(k)
def outer(k: int):
    yield 0
    yield from inner(k)
    yield 9
def passes_on(k: int):
    try:
        yield 1
        stop(k)
    except StopIteration:
        log.append("seen")
        raise
def by_value(f):
    yield 3
    f(1)
def through(k: int):
    # the inner one is finished; the error belongs to this function, not to a generator
    for x in inner(0): log.append(str(x))
    stop(k)
    return 7
def tell(name: str, f):
    try: print(name, f())
    except (StopIteration, RuntimeError, ValueError) as e: print(name, type(e).__name__, e)
tell("pairs", lambda: list(pairs([1, 2, 3, 4])))
tell("odd", lambda: [a + b for a, b in pairs([1, 2, 3])])
tell("caught", lambda: list(caught([1, 2])))
tell("plain", lambda: str(first([])))
tell("own", lambda: list(Three()))
tell("own next", lambda: [next(t) for t in [Three()]])
for k in range(3):
    tell(f"closing {k}", lambda: list(closing(k)))
    tell(f"outer {k}", lambda: list(outer(k)))
    tell(f"through {k}", lambda: str(through(k)))
tell("passes on", lambda: list(passes_on(1)))
tell("value", lambda: list(by_value(stop)))
tell("expression", lambda: list(next(iter(x)) for x in [[1], [2], [0][1:]]))
tell("sum", lambda: str(sum(first(x) for x in [[1], [0][1:]])))
# a generator expression that is used at once is one, a list that is used at once is none
tell("sum of a list", lambda: str(sum([first(x) for x in [[1], [0][1:]]])))
tell("any", lambda: str(any(first(x) > 5 for x in [[1], [0][1:]])))
tell("all of a list", lambda: str(all([first(x) > 0 for x in [[1], [0][1:]]])))
tell("length", lambda: str(len([x for x in [[1], [0][1:]] if first(x)])))
tell("condition", lambda: str(max(len(x) for x in [[1], [0][1:]] if first(x))))
tell("inner", lambda: str(sorted(y for x in [[1], [0][1:]] for y in range(first(x)))))
tell("outer list", lambda: str(sum(x for x in range(first([])))))
tell("good", lambda: str(sum(first(x) for x in [[1], [2]])))
def one_loop():
    for y in (first(x) for x in [[1], [0][1:]]): log.append(str(y))
    return "end"
tell("loop", one_loop)
def in_body():
    for y in (x for x in [[1], [0][1:]]): log.append(str(first(y)))
    return "end"
tell("in the body", in_body)
def inside():
    yield sum([first(x) for x in [[1], [0][1:]]])
tell("inside", lambda: list(inside()))
g = pairs([1, 2, 3])
print(next(g))
tell("by hand", lambda: next(g))
tell("after it", lambda: next(g, (0, 0)))
def nested():
    try:
        for a in outer(1): log.append(str(a))
    except RuntimeError as e:
        log.append(str(e))
        yield 1
    yield first([4])
    yield first([])
tell("nested", lambda: list(nested()))
print(log)
