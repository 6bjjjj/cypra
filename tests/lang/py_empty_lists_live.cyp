# An empty list, dict or set that is given to a function may be kept in an object, come back as the result, or be handed on and filled later. What isinstance() asks about
# its elements while it is empty must not decide what may be put into it.
import copy, pprint, sys
class Node:
    def __init__(self, name, kids):
        self.name = name
        self.kids = kids
    def html(self): return "<" + self.name + ">" + "".join([k.html() if isinstance(k, Node) else str(k) for k in self.kids])
print(Node("p", []).html())
class Box:
    def __init__(self, items): self.items = list(items)
    def texts(self): return len([x for x in self.items if isinstance(x, str)])
print(Box([]).texts())
def keep(items):
    for x in items:
        if isinstance(x, str): print("text", x)
    return items
a = keep([])
a.append("a")
b = keep({})
b["q"] = 1.5
c = keep([])
c.append(True)
print(a, b, c)
def deep(x):
    if isinstance(x, list): return [deep(y) for y in x]
    return x
d = deep([])
d.append("x")
print(d)
log = []
def note(items):
    for x in items:
        if isinstance(x, str): log.append(x)
    return len(items)
print(note([]))
log.append("z")
print(log)
def texts(xs): return [x for x in xs if isinstance(x, str)]
def fill(out):
    print(len(texts(out)))
    out.append("a")
    return out
def fill_real(out):
    print(len(texts(out)))
    out.append(2.5)
    return out
print(fill([]), fill_real([]))
pprint.pprint({})
pprint.pprint({"k": {}})
pprint.pprint([])
print(pprint.pformat({"a": {}, "b": 1}))
