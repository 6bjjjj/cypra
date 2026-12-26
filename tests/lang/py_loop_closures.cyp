# Functions made in a loop share its variable, also with a second loop over the same name
def a():
    fs = []
    for i in range(3): fs.append(lambda: i)
    return [f() for f in fs]
def b():
    fs = []
    for i in range(3): fs.append(lambda: i)
    for i in range(1): pass
    return [f() for f in fs]
def c():
    fs = []
    for i in range(3):
        x = i * 10
        fs.append(lambda: x)
    return [f() for f in fs]
def d():
    x = 0
    fs = []
    for i in range(3):
        x = i * 10
        fs.append(lambda: x)
    return [f() for f in fs]
print(a(), b(), c(), d())
