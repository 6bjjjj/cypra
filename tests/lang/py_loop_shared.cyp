# One variable of a name: a nested function sees what a loop has set
def a():
    k = -1
    def show(): return k
    for k in range(8): pass
    return show(), k
def b():
    k = "x"
    f = lambda: k
    out = [f()]
    for k in ["a", "b"]: out.append(f())
    return out, k
def c():
    fs = []
    for i in range(3): fs.append(lambda: i)
    return [f() for f in fs]
def d():
    i = 10
    def add():
        nonlocal i
        i += 100
    for i in range(3): add()
    return i
def e():
    def show(): return n
    for n in range(4): pass
    return show()
def g():
    x, y = 0, 0
    def both(): return x, y
    for x, y in [(1, 2), (3, 4)]: pass
    return both()
def h():
    line = "start"
    def show(): return line
    for i, line in enumerate(["p", "q"]): pass
    for line in ["1\n", "2\n"]: pass
    return show()
def j():
    k = 5
    def show(): return k
    r = [k for k in range(3)]
    return show(), r
def m():
    e = "none"
    def show(): return e
    for e in ("u", "v"): pass
    return show()
# a loop over a variable of the function around
def n():
    i, seen = 0, []
    def go():
        nonlocal i
        for i in range(5): seen.append(i)
    go()
    return i, seen
def o():
    total, k = 0, 100
    def add():
        nonlocal total
        total += k
    for k in range(4):
        add()
        for k in (10, 20): add()
    return total, k
def p():
    k = 1
    def show(): return k
    for k in []: pass
    first = show()
    for k in range(3):
        if k == 1: break
    return first, show()
def q():
    word = "none"
    def show(): return word
    for word, number in {"a": 1, "b": 2}.items(): number += 1
    return show()
def r():
    x = 0.5
    def show(): return x
    for x in [1.5, 2.5]: x *= 2
    return show()
def s():
    k = 0
    def numbers():
        while k < 3: yield k
    out = []
    g = numbers()
    for k in range(3): out.append(next(g))
    return out
k = -1
def top(): return k
for k in range(4): pass
print(top())
print('a', a())
print('b', b())
print('c', c())
print('d', d())
print('e', e())
print('g', g())
print('h', h())
print('j', j())
print('m', m())
print('n', n())
print('o', o())
print('p', p())
print('q', q())
print('r', r())
print('s', s())
# a name of the module does not hide the variable that the function sets later
def word(): return "module"
def late_names():
    def show(): return word
    word = 5
    return show()
def late_loop():
    def show(): return word
    for i, word in enumerate("xy"): pass
    return show()
def late_if(k):
    def show(): return word
    if k == 5: word = 1.5
    else: word = 2.5
    return show()
def not_late():
    def show(): return word()
    return show()
def declared():
    global count
    def show(): return count
    count = 7
    return show()
count = 1
print(late_names(), late_loop(), late_if(5), late_if(6), not_late(), declared(), word())
