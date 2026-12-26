# BAD MESSAGE (run with --debug): every frame of the call stack shows the line of the 'def', not the line of the call.
# expected (like Python): in <main> (bug_15.cyp:11), in middle (bug_15.cyp:9), in inner (bug_15.cyp:6)
# actual:                 in <main> (bug_15.cyp:1), in middle (bug_15.cyp:7), in inner (bug_15.cyp:4)
def inner(xs: list[int], i: int) -> int:
    y = 1
    return xs[i] + y
def middle(i: int) -> int:
    a = [1, 2]
    return inner(a, i)
x = 0
print(middle(5))
