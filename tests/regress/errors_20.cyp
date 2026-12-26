# BAD MESSAGE: assigning an outer function's variable without 'nonlocal'.
# expected: hint: add 'nonlocal n' (as is done for 'global')
# actual:   error: 'n' is not defined
def outer():
    n = 0
    def inner():
        n += 1
    inner()
    return n
print(outer())
