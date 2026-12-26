# expected (Python 3.12): 1.0 1.0   -- actual: 0.9999999999999999 0.0  (sum() of floats is compensated since Python 3.12)
print(sum([0.1] * 10), sum([1e100, 1.0, -1e100]))
