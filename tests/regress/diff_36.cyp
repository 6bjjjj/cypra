# expected (Python): True True True False   -- actual: "a value of type set[int] cannot be ordered" (subset tests <= < >= > on sets)
a, b = {1, 2}, {1, 2, 3}
print(a <= b, a < b, b >= a, b < a)
