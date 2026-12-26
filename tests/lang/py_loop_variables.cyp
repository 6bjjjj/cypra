def last(xs):
    for x in xs:
        pass
    return x

print(last([1, 2, 3]), last("abc"))
try:
    last([1][1:])
except UnboundLocalError as e:
    print(type(e).__name__, e)

def diffs(xs):
    out = []
    for i, x in enumerate(xs):
        if i > 0:
            out.append(x - prev)
        prev = x
    return out
print(diffs([1, 4, 9, 16]))

def find(words):
    for w in words:
        found = len(w) > 3
        if found:
            break
    print(w, found)
find(["a", "bcd", "efgh", "x"])

for i in range(5):
    if i % 2 == 0:
        even = i
    else:
        print(i, even)
print(i, even)

n = 10
while n > 3:
    n -= 4
    last_n = n
print(last_n)

for line in ["a=1", "b=2"]:
    if line.startswith("b"):
        print("previous", old)
    old = line

def gen(xs):
    for x in xs:
        yield x
    yield x * 10
print(list(gen([1, 2])))

total = 0
for i in range(1000):
    total += i
print(i, total)

def grid(n):
    s = 0
    xs = [0] * n
    for i in range(n):
        for j in range(n):
            xs[j] = i * j
            s += xs[j]
    return i, j, s
print(grid(4))
for k, v in {"a": 1, "b": 2}.items():
    pass
print(k, v)
try:
    for q in []:
        pass
    print(q)
except NameError as e:
    print("NameError:", e)
