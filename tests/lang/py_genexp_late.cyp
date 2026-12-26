# A generator expression reads the variables of the function when it runs, not where it is written, as a closure does; only its first
# iterable is evaluated at once. A ':=' inside assigns the variable of the function (compared with Python).
def rebound_later():
    k = 1
    g = (k * i for i in range(3))
    k = 10
    return list(g)
print(rebound_later())

def list_grows():
    base = [1, 2]
    g = (b + len(base) for b in base)
    base.append(3)
    return list(g)
print(list_grows())

def first_iterable_now():
    a = [1, 2, 3]
    g = (x + y for x, y in zip(a, a))
    a = [10, 20, 30]
    return list(g)
print(first_iterable_now())

def made_in_loop(xs):
    scale = 2
    gens = []
    for s in range(3):
        gens.append(x * scale for x in xs)
        scale = scale + 1
    return [list(g) for g in gens]
print(made_in_loop([1, 2]))

def between_steps():
    k = 1
    g = (k * i for i in range(3))
    k = 2
    first = next(g)
    k = 3
    return first, list(g)
print(between_steps())

def loop_over():
    k = 1
    out = []
    for v in (k * i for i in range(3)):
        out.append(v)
        k = 10
    return out
print(loop_over())

def from_inner_function():
    scale = 2
    def make(xs):
        return (x * scale for x in xs)
    g = make([1, 2, 3])
    scale = 5
    return list(g)
print(from_inner_function())

def consumer(it):
    return [v + 1 for v in it]
def passed_on():
    k = 1
    r = consumer(k * i for i in range(3))
    k = 7
    return r, k
print(passed_on())

def consumed_at_once(xs):
    w = 0.5
    total = 0.0
    for step in range(3):
        total += sum(w * x for x in xs)
        w = w * 2
    return total, max(w * x for x in xs)
print(consumed_at_once([1.0, 2.0]))

def in_comprehension():
    gens = [(x * i for i in range(2)) for x in range(3)]
    return [list(g) for g in gens]
print(in_comprehension())

def walrus_running():
    n = 0
    g = ((n := n + v) for v in range(4))
    return list(g), n
print(walrus_running())

def walrus_last(xs):
    last = -1
    g = (last := x for x in xs)
    for v in g:
        pass
    return last
print(walrus_last([3, 4, 5]))

def walrus_sum(xs):
    total = 0
    s = sum((total := total + x) for x in xs)
    return s, total
print(walrus_sum([1, 2, 3]))

k = 1
g = (k * i for i in range(3))
k = 10
print(list(g))
count = 0
g2 = ((count := count + 1) for _ in range(3))
print(list(g2), count)
