# expected (Python): [1, 2, 3, 9]   -- actual: [1, 9]
# slice assignment evaluates the bounds (and the container) before the right side; Python evaluates the right side first
n = 1
def g():
    global n
    n = 3
    return [9]
xs = [1, 2, 3, 4]
xs[n:] = g()
print(xs)
