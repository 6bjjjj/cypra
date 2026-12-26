# A function that can reach its end without a return gives None there.
def f(x):
    if x > 0: return 7
def find(xs, t):
    for x in xs:
        if x == t: return 1
def g(x):
    if x == 1: return 7
    elif x == 2: return -8
print(f(1), f(0), find([1, 2], 5), g(1), g(2), g(3))
print(f(0) is None)
