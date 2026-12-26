# Expected: "1 None {}". Actual: "expected int for 'default' of pop() but got None": the idiom d.pop(key, None) is rejected.
d = {"a": 1}
print(d.pop("a", None), d.pop("a", None), d)
