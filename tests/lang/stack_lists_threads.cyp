# Small lists in functions stay on the stack when the program has threads, except those that other threads get
def lanes(n: int, k: int) -> float:
    s, t = [0.0] * 8, [1.0] * 8
    for i in range(n):
        for j in range(8):
            s[j] += t[j] * k
            t[j] += 0.5
    return sum(s)
def shared(n: int) -> int:
    seen = [0] * 16
    parallel for i in range(16): seen[i] = i * n
    return sum(seen)
def inner(n: int) -> int:
    out = [0] * 40
    parallel for i in range(40):
        a, b = [i, i + 1, i + 2], [n] * 3
        for k in range(3): a[k] *= b[k]
        out[i] = a[0] + a[2]
    return sum(out)
def work(xs: list[int]) -> int:
    xs[0] += 100
    return sum(xs)
def handed(n: int) -> (int, int):
    xs = [n, n + 1, n + 2]
    t = spawn work(xs)
    xs[1] = 50
    return (t.join(), sum(xs))
def through(xs: list[int]) -> int:
    total = 0
    parallel for i in range(len(xs)): total += xs[i] * 2
    return total
def caller(n: int) -> int:
    ys = [n, 2 * n, 3 * n, 4 * n]
    return through(ys) + through([1, 2, 3])
def pair(a: list[int]) -> (list[int], list[int]):
    a, b = [a[0], 1], a
    return (a, b)
print(lanes(10, 3), shared(3), inner(2), handed(5), caller(10), pair([7]))
print([parallel [lanes(5, i) for i in range(6)]][0])
ch = Channel[list[int]](4)
def send(n: int):
    m = [n, n]
    ch.send(m)
    m[0] = 0
send(4)
print(ch.recv())
