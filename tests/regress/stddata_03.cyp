# FIXED in the 12:43 compiler.
# Expected: prints "1 2" then "a", as the same two lines do inside a function.
# Happens (module level only): error: expected str for 'x' ... 'x' is int since this assignment.
# The variable was first bound by destructuring a *list* in a loop target; then another loop at module level uses the name with another type.
for x, y in [[1, 2]]: print(x, y)
for x in ["a"]: print(x)
