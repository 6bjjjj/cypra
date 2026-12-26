# Which variable does a closure see? A name may get a value of another type before a closure captures it (compared with Python).
class V:
    def __init__(self, x): self.x = x
    def __add__(self, other):
        other = other if isinstance(other, V) else V(other)
        def total(): return self.x + other.x
        return V(total())
    def __mul__(self, other):
        other = other if isinstance(other, V) else V(other)
        out = V(self.x * other.x)
        def back(): out.x += other.x
        back()
        back()
        return out
print((V(1) + V(2)).x, (V(1) + 5).x, (V(3) * 4).x, (V(3) * V(4)).x)

def rebound_before(n):
    n = n + 1
    n = n * 2
    f = lambda: n
    return f()
def rebound_after(n):
    f = lambda: n
    n = n + 1
    return f()
def both(n):
    n += 1
    f = lambda: n
    a = f()
    n += 10
    return a, f()
def aug(n):
    f = lambda: n
    n += 5
    return f()
print(rebound_before(3), rebound_after(3), both(3), aug(3))

def in_loop():
    fs = []
    for i in range(3):
        x = i * 10
        fs.append(lambda: x + i)
    return [f() for f in fs]
def in_while():
    fs = []
    k = 0
    while k < 3:
        fs.append(lambda: k)
        k += 1
    return [f() for f in fs]
def made_before_loop():
    x = 0
    f = lambda: x
    out = []
    for i in range(3):
        x = i * i
        out.append(f())
    return out
def loop_then_closure():
    x = 0
    for i in range(4): x += i
    f = lambda: x + i
    return f()
print(in_loop(), in_while(), made_before_loop(), loop_then_closure())

def self_reference():
    def f(n): return 1 if n < 2 else n * f(n - 1)
    return f(5)
print(self_reference())
def counter():
    n = 0
    def up():
        nonlocal n
        n += 1
        return n
    up()
    n = n + 10
    up()
    return n, up()
def two_levels(a):
    a = a + 1
    def f():
        def g(): return a * 2
        return g()
    b = f()
    a = 100
    return b, f()
print(counter(), two_levels(3))

def branches(c):
    if c: x = 1
    else: x = 2
    f = lambda: x
    if c: x = 5
    return f()
def only_one_branch(c):
    x = 1
    if c:
        f = lambda: x
        x = 7
        return f()
    x = 3
    g = lambda: x
    return g()
print(branches(True), branches(False), only_one_branch(True), only_one_branch(False))

def handlers():
    log = []
    msg = "start"
    say = lambda: log.append(msg)
    say()
    try:
        msg = "in"
        raise ValueError("x")
    except ValueError as e:
        msg = "caught " + str(e)
        say()
    finally:
        msg = "last"
        say()
    return log
def defaults():
    fs = []
    for i in range(3):
        fs.append(lambda x, i=i: x + i)
    return [f(10) for f in fs]
def comps():
    fs = [lambda: k for k in range(3)]
    gs = [lambda k=k: k for k in range(3)]
    return [f() for f in fs], [g() for g in gs]
print(defaults(), comps())

def walrus(xs):
    if (n := len(xs)) > 2:
        f = lambda: n
        n = 0
        return f()
    f = lambda: n + 100
    return f()
print(walrus([1, 2, 3]), walrus([1]))

def another_type(v):
    v = str(v)
    f = lambda: v + "!"
    return f()
def another_type_twice(v):
    v = [v, v]
    n = len(v)
    f = lambda: n + v[0]
    v = v + [1]
    return f(), len(v)
def swap(a, b):
    a, b = b, a
    f = lambda: (a, b)
    return f()
def gen(n):
    n = n + 1
    f = lambda: n
    for i in range(2):
        yield f() + i
    n = 50
    yield f()
print(another_type(3), another_type_twice(4), swap(1, 2), list(gen(5)))

def matched(p):
    match p:
        case (a, b):
            a = a + 1
            f = lambda: a * b
            b = 10
            return f()
print(matched((2, 3)))
