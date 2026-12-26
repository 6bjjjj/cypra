# sum(), len(), min() and max() of a list that is written right there: no list is made, the result is the same
xs = [3, 4, 5, 12]
def g(x):
    calls.append(x)
    return x * x
calls = []
print(sum([g(x) for x in xs]), calls)
print(sum([g(x) for x in xs if x % 2 == 0], 100), calls)
print(len([x for x in xs if x > 3]), len([g(x) for x in xs if x > 3]), calls)
print(len([(x, y) for x in xs for y in xs if x < y]), len([1 for x in xs]), len([x for x in []]))
print(sum([0.1 for i in range(10)]), sum([x / 3 for x in xs]), sum([]), sum([[1, 2], [3]], []))
print(min([g(x) for x in xs]), max([g(x) for x in xs if x < 9]), max([-x for x in xs], default=0), max([x for x in xs if x > 99], default=-1))
print(sum([len(w) for w in "a few more words".split()]), len([c for c in "banana" if c == "a"]))
x = 7
print(sum([x for x in xs]), x, len([x for x in xs if x == 7]), x)
try: print(max([x for x in xs if x > 99]))
except ValueError as e: print("ValueError")
