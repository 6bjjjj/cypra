import sys
from collections import Counter, defaultdict, deque, namedtuple

text = """the quick brown fox jumps over the lazy dog
the dog sleeps and the fox runs
a quick test of the word counter"""

words = text.split()
c = Counter(words)
print(c.most_common(3))
d = defaultdict(list)
for w in words:
    d[len(w)].append(w)
for k in sorted(d):
    print(k, sorted(set(d[k])))
Point = namedtuple("Point", ["x", "y"])
p = Point(3, 4)
print(p, p.x + p.y, p[0])
x, y = p
print(x * y)
q = deque(maxlen=3)
for i in range(6):
    q.append(i)
print(list(q), q[0], q[-1])
q.rotate(1)
print(q)
dd = defaultdict(int)
for ch in "mississippi":
    dd[ch] += 1
print(dict(dd))
print(sorted(dd.items(), key=lambda kv: (-kv[1], kv[0])))
c.update(["the", "the"])
print(c["the"], c["missing"])
print(Counter(list("hello")) - Counter(list("help")))
