# The type of a value may say which function it is. What gives the function runs all the same, once and first.
def add(a, b): return a + b
def sub(a, b): return a - b
def pick(what):
    print("pick", what)
    return add
class P:
    def __init__(self, n): self.n = n
def which():
    print("which")
    return P
def size():
    print("size")
    return len
print(pick("a")(1, 2))
fs = [add, add]
print(fs.pop()(1, 2), len(fs))
print(which()(3).n, size()([1, 2]))
print([pick("b"), add][0](4, 5), {"+": pick("d")}["+"](1, 1))
print((pick("c") if len(fs) else add)(1, 1))
print(pick("n").__name__)
def dec(f):
    print("dec")
    def inner(x): return f(x) + 1
    return inner
print(dec(lambda x: x * 2)(5))
n = [0]
def count():
    n[0] += 1
    return add
for i in range(3): count()(i, i)
print(n)


# the same names in a second part
import functools

def neg(x): return -x
log = []
def choose(w, f=add):
    log.append(w)
    return f
def one(w):
    log.append(w)
    return neg
def apply(f, x): return f(x)
print(apply(one("apply"), 3), list(map(one("map"), [1, 2])), sorted([1, 3, 2], key=one("sort")))
print(functools.reduce(choose("reduce"), [1, 2, 3]), max([1, 5, 2], key=one("max")))
f = choose("assign")
choose("alone")
g = [one("in a list")]
print(g[0](1), len(g), f(1, 1))
print(callable(one("callable")))
h = one("walrus") if len(g) else neg
print(h(3))
print([one("comp")(i) for i in range(2)])
def outer():
    log.append("outer")
    @choose("deco", lambda q: q)
    def inner(x): return x + 1
    return inner
print(outer()(1), one(one("nested").__name__)(2))
print(neg.__name__, one("doc").__doc__)
class K:
    def __init__(self): self.f = one("field")
    def get(self):
        log.append("get")
        return self
    def run(self, x): return x * 2
print(K().get().run(4), K().f(5), K().get().f(6))
print(log)
try:
    print({"+": add}["-"](1, 1))
except KeyError as e:
    print("KeyError", e)
fs = [add]
try:
    print(fs[3](1, 2))
except IndexError as e:
    print("IndexError", e)
