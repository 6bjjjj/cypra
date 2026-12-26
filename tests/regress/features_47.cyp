# EXPECTED: ['A', 'b', 'c'] ['A']
# ACTUAL:   error: function str has no attribute 'lower'
print(sorted(["b", "A", "c"], key=str.lower), list(map(str.upper, ["a"])))
