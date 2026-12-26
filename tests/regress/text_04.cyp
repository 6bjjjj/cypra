# expected: prints 1 and s (x is never read after the if statement, so each branch could have a variable of its own)
# happens:  "expected int for 'x' but got str". The rule is documented (SPEC section 4), but it hits every program that uses short names
#           like x, name, value, parts in several branches of an if/elif chain or a match; after the statement a new type is fine.
def show(n):
    if n > 0:
        x = 1
        print(x)
    else:
        x = "s"
        print(x)
show(1)
show(0)
