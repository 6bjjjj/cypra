# The right side of a comparison changes the dict of the left side: a view shows what is there when the two are compared
from collections import OrderedDict, defaultdict
def grow(d, k):
    d[k] = 1
    return d
def say(n, d):
    print("side", n)
    return d
d = {"x": 1}
print(d.keys() == grow(d, "a").keys(), d.items() == grow(d, "b").items(), d.keys() != grow(d, "c").keys())
print(d.items() <= grow(d, "d").items(), d.keys() <= grow(d, "e").keys(), d.keys() < grow(d, "f").keys())
print(d.keys() >= grow(d, "g").keys(), d.items() >= grow(d, "h").items(), d.items() > grow(d, "i").items())
e = {"x": 1}
print(e.keys() == grow(e, "q").keys() == grow(e, "r").keys(), e.items() == grow(e, "s").items() == grow(e, "t").items())
print(say(1, d).keys() == say(2, e).keys(), say(1, e).items() <= say(2, d).items() <= say(3, d).items())
o = OrderedDict([("x", 1)])
print(o.keys() == grow(o, "a").keys(), o.items() <= grow(o, "b").items())
n = defaultdict(int)
n["x"] = 1
print(n.keys() == grow(n, "a").keys(), n.items() >= grow(n, "b").items())
print(len(d), len(e), len(o), len(n))
