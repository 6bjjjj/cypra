# error: 'arg' holds values of different types on the paths that lead here
def parse(arg):
    try:
        arg = int(arg)
    except ValueError:
        pass
    return arg
print(parse("1"))
