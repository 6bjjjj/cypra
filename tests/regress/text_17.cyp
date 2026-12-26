# expected (Python): {'ab': [1]} then {'x': 2}
# happens:  {'a': 'b'} for the first line, without any error; the second stops with "ValueError: cannot unpack: expected exactly 2 values but got 1".
#           dict(obj) for an object that is not a built-in dict loops over it (so it gets the keys) and unpacks each two-letter key into a
#           pair. dict(x) should use x.items() when the class has it. dict(counter) and dict(default_dict) are everyday Python.
from collections import Counter, defaultdict
groups = defaultdict(list)
groups["ab"].append(1)
print(dict(groups))
print(dict(Counter(["x", "x"])))
