# expected (Python): [2, 2, 2] / [2, 2, 2]   -- actual: [0, 1, 2] / [2, 2, 2]
# A closure captures the loop variable per iteration, UNLESS unrelated code later assigns the same name again: then it is shared.
# The meaning of the first loop must not depend on the last line of the function.
def a():
    fs = []
    for i in range(3): fs.append(lambda: i)
    print([f() for f in fs])
def b():
    fs = []
    for i in range(3): fs.append(lambda: i)
    print([f() for f in fs])
    for i in range(5): pass
a()
b()
