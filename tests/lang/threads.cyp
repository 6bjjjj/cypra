def work(n: int) -> int:
    t = 0
    for i in range(n): t += i % 7
    return t
ts = [spawn work(100000 * i) for i in range(1, 5)]
print([t.join() for t in ts], [work(100000 * i) for i in range(1, 5)])
n = 1000000
total = 0
fs = 0.0
parallel for i in range(n):
    total += i
    fs += 1.0 / (i + 1)
print(total, f"{fs:.9f}")
out = [0] * 10
parallel for i in range(10):
    out[i] = work(i * 10)
print(out)
names = parallel [f"item {i * i}" for i in range(5)]
print(names)
def producer(ch: Channel[int], n: int):
    for i in range(n): ch.send(i)
    ch.close()
ch = Channel[int](4)
t = spawn producer(ch, 100)
s = 0
for v in ch: s += v
t.join()
print(s, ch.recv())
def bad(x: int) -> int:
    if x > 2: raise ValueError(f"bad {x}")
    return x
t2 = spawn bad(3)
try:
    t2.join()
except ValueError as e:
    print("caught", e)
class Tree:
    v: int
    kids: list[Tree]
def build(d: int) -> Tree: return Tree(d, [build(d - 1) for _ in range(2)] if d > 0 else [])
def size(t: Tree) -> int: return 1 + sum(size(k) for k in t.kids)
tt = spawn build(10)
tree = tt.join()
print(size(tree), (spawn size(tree)).join())
words = ["a", "bb", "ccc"]
lens = [0] * 3
parallel for i in range(len(words)):
    tmp = []
    for c in words[i]: tmp.append(c)
    lens[i] = len(tmp)
print(lens)
