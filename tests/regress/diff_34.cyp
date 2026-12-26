# expected (Python): {}   -- actual: "expected int for 'default' of pop() but got None"; d.get(k, None) is accepted, d.pop(k, None) is not
d = {"a": 1}
d.pop("zz", None)
d.pop("a", None)
print(d)
