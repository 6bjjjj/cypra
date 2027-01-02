# keys() and items() are compared as sets: == and !=, <= and <, in a chain, and for the dicts of the library
import json
from collections import OrderedDict, Counter, defaultdict
a = {"x": 1, "y": 2}
b = {"y": 2, "x": 1}
c = {"x": 1, "y": 2}
print("chained", a.keys() == b.keys() == c.keys(), a.items() == b.items() == c.items(), a.keys() == b.keys() != c.keys())
d, e = defaultdict(int), defaultdict(int)
d["p"] += 1
d["q"] += 2
e["q"] += 2
e["p"] += 1
print("defaultdict", d == e, d.keys() == e.keys(), d.items() == e.items(), d.keys() != e.keys())
print("OrderedDict", OrderedDict(a).keys() == OrderedDict(b).keys(), OrderedDict(a).items() == OrderedDict(b).items(), OrderedDict(a) == OrderedDict(b))
print("Counter", Counter("ab").keys() == Counter("ba").keys(), Counter("ab").items() == Counter("ba").items(), Counter("aab").items() == Counter("ba").items())
print("mixed", a.keys() == OrderedDict(b).keys(), Counter("xyy").items() == a.items(), Counter("xyy").items() != a.items())
v, w = json.loads('{"x": 1, "y": [2]}'), json.loads('{"y": [2], "x": 1}')
print("json", v.keys() == w.keys(), v.items() == w.items(), v.keys() != w.keys(), v == w)
one = {"y": 1}
print("subset", b.keys() <= a.keys(), one.keys() <= a.keys(), a.keys() < b.keys(), one.keys() >= a.keys(), one.keys() < a.keys(), a.keys() > one.keys())
print("items", {"y": 2}.items() <= a.items(), one.items() <= a.items(), a.items() <= b.items(), a.items() < b.items(), a.items() > {"y": 2}.items(), a.items() >= {"y": 2}.items())
need = {"host": "", "port": ""}
given = {"port": "1", "user": "u", "host": "h"}
if need.keys() <= given.keys() and not given.keys() <= need.keys(): print("all given")
print({}.keys() <= a.keys(), {"x": 1}.keys() <= {"x": 2}.keys() <= {"x": 3, "z": 1}.keys())
made = []
def make(n: int) -> dict[int, int]:
    made.append(n)
    return {i: i for i in range(n)}
print(make(2).keys() <= make(3).keys() <= make(4).keys(), make(5).items() < make(4).items() < make(3).items(), made)
