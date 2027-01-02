# iter(d.values()) and iter(d.items()) go over the dict itself: a change of its size is an error at the next element, a new value is seen, and nothing is copied
d = {i: i * i for i in range(5)}
for kind in range(3):
    for how in range(3):
        e = {1: 10, 2: 20, 3: 30}
        if kind == 0: it = iter(e.values())
        elif kind == 1: it = iter([k + v for k, v in e.items()])
        else: it = iter(e.values())
        print(next(it), end=" ")
        if how == 1: e[9] = 90
        if how == 2: e[2] = 21
        try: print(next(it), next(it), next(it, -1))
        except RuntimeError as x: print("RuntimeError", x)
pairs = iter(d.items())
print(next(pairs), list(pairs), next(pairs, None))
d[7] = 1
more = iter(d.items())
del d[0]
try: print(next(more))
except RuntimeError as x: print("RuntimeError", x)

# the oldest entry, taken away again and again: as a queue; once it took time for every hole in front of it
q = {i: i for i in range(60000)}
total = 0
n = 60000
while q:
    k = next(iter(q))
    total += q[k]
    del q[k]
    if k % 3 == 0 and n < 90000:
        q[n] = n
        n += 1
print(total, n, len(q))
small = {i: -i for i in range(6)}
while small:
    k, v = next(iter(small.items()))
    first = next(iter(small.values()))
    del small[k]
    if k == 2: small[10] = 5
    print(k, v, first, list(small), end="; ")
print()
