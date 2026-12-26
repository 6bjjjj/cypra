# expected: 1 None -
# happens:  error: expected str for 'default' of get() but got None      (d.get("z", None) written directly is accepted)
def look(d, key, default=None): return d.get(key, default)
d = {"x": "1"}
print(look(d, "x"), look(d, "z"), look(d, "z", "-"))
