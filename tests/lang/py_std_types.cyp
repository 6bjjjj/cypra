from types import SimpleNamespace
p = SimpleNamespace(name="Ali", age=30, tags=["a", "b"], size=1.5)
print(p.name.upper(), p.age + 1, p.tags, p.size * 2, p, len(p.tags))
q = SimpleNamespace(x=1)
print(q.x, vars(q))
d = {"a": 1}
d.update(c=3)
d.update([("z", 1)], b=2)
d.update({"a": 5}, a=6)
print(d)
s = {"q"}
s.update(["x"], ["y"])
print(sorted(s))
