# EXPECTED: a message such as "Cypra has no '?[': write xs![0], or check 'if xs is not None:' first"
# ACTUAL:   error: a type is not a value     (xs? is taken for an optional type; x?.f works, so x?[0] is tried next)
xs: list[int]? = [1]
print(xs?[0])
