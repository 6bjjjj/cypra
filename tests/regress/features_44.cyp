# EXPECTED: 3
# ACTUAL:   error: cannot mix int and u64
xs: list[u64] = [1, 2]
print(sum(xs))
