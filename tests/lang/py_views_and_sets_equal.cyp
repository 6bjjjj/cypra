# keys() and items() of a dict compared with a set
from collections import OrderedDict, Counter
d = {"x": 1, "y": 2}
print(d.keys() == {"x", "y"}, {"x", "y"} == d.keys(), d.keys() != {"x", "y"}, d.keys() == {"x"}, {"y"} != d.keys())
print(d.keys() >= {"x"}, d.keys() > {"x", "y"}, d.keys() <= {"x", "y", "z"}, {"x"} < d.keys(), {"x"} >= d.keys(), d.keys() == set())
print(d.items() == {("x", 1), ("y", 2)}, d.items() >= {("x", 1)}, {("x", 2)} <= d.items(), d.items() != {("x", 1)})
print(OrderedDict([("a", 1)]).keys() == {"a"}, Counter("ab").keys() == {"a", "b"}, {1: "a"}.keys() == {1})
class Ne:
    def __eq__(self, o): return True
    def __ne__(self, o): return True
a = {"x": Ne()}
b = {"x": Ne()}
print(a.items() == b.items(), a.items() <= b.items(), a.items() >= b.items())
print({1: "a"}.keys() == {1.0}, {1.0: "a"}.keys() >= {1})
