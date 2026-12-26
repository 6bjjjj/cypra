# EXPECTED: cleanup, [1]
# ACTUAL:   error: 'yield' inside 'try' or 'with' is not supported
def g():
    try:
        yield 1
    finally:
        print("cleanup")
print(list(g()))
