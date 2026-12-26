# The result of a function that hands out an element of a list which is always empty: nobody knows its type, and there is none to know
def first(xs):
    for x in xs:
        return x
    raise ValueError("empty")
xs = []
try: print(first(xs))
except ValueError as e: print("ValueError", e)
def last(ys):
    if ys: return ys[-1]
print(last([]), last(xs))
