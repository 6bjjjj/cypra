# BAD MESSAGE: 'cannot tell the type of this value yet / add a type annotation' for a variable that is plainly an int.
# expected: cannot loop over the pairs: 'cannot unpack int into 2 names' (hint: enumerate(xs)); same for the lines below
# actual:   error: cannot tell the type of this value yet; hint: add a type annotation, e.g. 'xs: list[int] = []'
# Other forms: x = 5; x[0]    x = 5; x.toString()    len(5)    a, b = 5    (-5).abs()    with 5 as x: ...
xs = [5, 6]
for i, x in xs: print(i, x)
