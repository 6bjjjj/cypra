def fib(n):
    a, b = 0, 1
    while a < n:
        yield a
        a, b = b, a + b

def take(it, n):
    out = []
    for x in it:
        if len(out) == n:
            break
        out.append(x)
    return out

def primes():
    found = []
    n = 2
    while True:
        if all(n % p for p in found if p * p <= n):
            found.append(n)
            yield n
        n += 1

print(list(fib(100)))
print(take(primes(), 15))

def flatten(xs):
    for x in xs:
        if isinstance(x, list):
            yield from flatten(x)
        else:
            yield x

print(list(flatten([[1, 2], [3], [4, 5, 6]])))

def pairs(xs):
    it = iter(xs)
    prev = next(it)
    for x in it:
        yield prev, x
        prev = x

print(list(pairs([1, 2, 3, 4])))

class Countdown:
    def __init__(self, start):
        self.start = start
    def __iter__(self):
        n = self.start
        while n > 0:
            yield n
            n -= 1

print([x * x for x in Countdown(5)])
g = (x for x in range(10) if x % 3 == 0)
print(next(g), next(g), list(g))
total = sum(x * x for x in range(1000) if x % 2)
print(total)

def chunks(xs, size):
    for i in range(0, len(xs), size):
        yield xs[i:i + size]

for ch in chunks("abcdefgh", 3):
    print(ch, end=" ")
print()
gen = fib(10)
for v in gen:
    if v > 3:
        break
print(v, next(gen))
