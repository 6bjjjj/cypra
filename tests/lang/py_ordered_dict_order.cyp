# Reordering, removing and adding at both ends, against CPython
from collections import OrderedDict
d: OrderedDict[int, int] = OrderedDict()
seed = 7
log: list[int] = []
for step in range(20000):
    seed = (seed * 1103515245 + 12345) % 2147483648
    k = (seed >> 8) % 60
    what = (seed >> 20) % 12
    if what < 4: d[k] = step
    elif what < 6:
        if k in d: d.move_to_end(k)
    elif what < 8:
        if k in d: d.move_to_end(k, last=False)
    elif what == 8:
        if d: log.append(d.popitem()[0])
    elif what == 9:
        if d: log.append(d.popitem(last=False)[0])
    elif what == 10:
        if k in d: del d[k]
    elif step % 500 == 10: d.clear()
    if step % 997 == 0: log.extend(d.keys())
print(len(d), list(d.items()))
print(sum(log), len(log), log[-30:])

# a cache that throws out what was not used for the longest time
cache: OrderedDict[str, int] = OrderedDict()
hits = 0
for i in range(30000):
    seed = (seed * 1103515245 + 12345) % 2147483648
    name = "k" + str((seed >> 9) % 900 * ((seed >> 5) % 900) // 900)
    if name in cache:
        hits += 1
        cache[name] += 1
        cache.move_to_end(name)
    else:
        if len(cache) == 200: cache.popitem(last=False)
        cache[name] = 1
print(hits, len(cache), list(cache.items())[:5], list(reversed(cache))[:5])

# only to the front, and mixed with a copy
f: OrderedDict[int, str] = OrderedDict()
for i in range(100): f[i] = str(i)
for i in range(0, 100, 3): f.move_to_end(i, last=False)
g = f.copy()
g.move_to_end(50)
g[1000] = "new"
print(list(f)[:8], list(f)[-3:], list(g)[-3:], f == g, len(f), len(g))
for i in range(5): print(f.popitem(last=False), f.popitem())
try: f.move_to_end(12345)
except KeyError as e: print("KeyError", e)
e: OrderedDict[int, int] = OrderedDict()
try: e.popitem(last=False)
except KeyError as x: print("KeyError", x)
e[1] = 2
e.move_to_end(1)
e.move_to_end(1, last=False)
print(e.popitem(last=False), len(e), list(e))
e[5] = 6
print(list(e.items()), e.get(5), e.get(6), e.get(6, 9), e.pop(5), e.pop(5, -1), e.setdefault(3, 4))
