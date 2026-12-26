# EXPECTED: prints [1, 2] 5: x in the lambda is the variable of its own comprehension
# HAPPENS:  error: this function uses 'x', which the enclosing function defines later
def main():
    f = lambda: [x for x in [1, 2]]
    print(f())
    x = 5
    print(x)
main()
