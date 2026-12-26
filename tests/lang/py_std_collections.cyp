from collections import deque, Counter, defaultdict, OrderedDict, ChainMap
from functools import partial
print(Counter("hello"), Counter({"a": 2, "b": 1}), Counter(a=3, b=1), Counter([1, 1, 2]).most_common(1), Counter(x for x in "aab"))
c = Counter("abca")
c.update("aab"); c.update({"z": 5}); c.update(a=10); c.subtract("a")
print(c, c.total(), sorted(c), max(c, key=c.get), c == {"a": 14, "b": 3, "c": 1, "z": 5}, dict(c), list(c.elements())[:3], c["none"])
print(deque("abc"), deque(range(5), maxlen=3), deque((1, 2)), deque([3, 4]), deque([1, 2, 3], 2))
d = deque([1, 2, 3])
d += [4, 5]
d.extendleft([0])
d.rotate(2)
print(d, d * 2, d[0], d.index(3), 3 in d, list(reversed(d)), d == deque([4, 5, 0, 1, 2, 3]))
g = defaultdict(list)
for w in ["apple", "avocado", "bean"]: g[w[0]].append(w)
print(g, dict(g), g["x"], len(g), g == {"a": ["apple", "avocado"], "b": ["bean"], "x": []})
h = defaultdict(int, {"a": 1})
h["b"] += 2
print(h, sorted(h.items()), defaultdict(int, [("q", 1)]), defaultdict(float, x=1.5), defaultdict(str, {1: "a"}))
o = OrderedDict([("b", 1), ("a", 2)])
o.move_to_end("b")
print(o, OrderedDict(x=1, y=2), OrderedDict({"k": 1}), list(o), o == {"a": 2, "b": 1}, OrderedDict(sorted({"z": 1, "y": 2}.items())), o.popitem(last=False))
base = {"color": "red", "user": "guest"}
opts = {"user": "admin"}
cm = ChainMap(opts, base)
print(cm, cm["user"], cm["color"], cm.get("nope", "-"), "color" in cm, len(cm), sorted(cm), list(cm.items()), dict(cm))
kid = cm.new_child({"color": "blue"})
kid["size"] = "big"
print(kid, kid.parents, kid["color"], kid["user"], opts)
try: cm["zzz"]
except KeyError as e: print("KeyError", e)
def power(b, e, plus=0): return b ** e + plus
square = partial(power, e=2)
cube = partial(power, e=3, plus=1)
two = partial(power, 2)
print(square(5), cube(2), two(8), two(8, plus=1), list(map(partial(max, 3), [1, 5])), partial(int, base=2)("101"), partial(print, "a", sep="-")("b"))
