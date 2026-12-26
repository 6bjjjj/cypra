# BAD MESSAGE: 'del x' is not mentioned.
# expected: 'x' was deleted (note at the del).   actual: 'x' may be used before it is assigned; hint: assign it on every path; note: it is assigned here (line 5)
x = 5
del x
print(x)
