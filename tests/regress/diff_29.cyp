# expected (Python): [1, 2] / [(1, 2)] / {'a': 'b'} / 5!
# actual: "expected int for this element but got (int, int)" and "expected int for 'x' but got str".
# SPEC 4: re-assigning with another type in the same block starts a new variable; it works for `x = input(); x = int(x)`
# but not when the new value is a list/dict/set literal or comprehension, nor for a parameter.
r = [1, 2]
print(r)
r = [(1, 2)]
print(r)
r = {1: 2}
r = {"a": "b"}
print(r)
def f(x):
    x = str(x)
    return x + "!"
print(f(5))
