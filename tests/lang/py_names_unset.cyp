# A name that has no value (yet, or any more) is an error where it is read, whatever sets it: :=, for, del, global in another function.
def f(n: int) -> str:
    for x in range(n):
        if (a := a) == 0: pass
    return "read"
try: print(f(3))
except UnboundLocalError as e: print(e)
def g() -> str:
    try: return str(d)
    except NameError as e: return str(e)
print(g())
for x in range(4):
    if x > 2 and (d := x * 5) > 1: pass
print(g())
def h(n: int) -> str:
    r = ""
    v = 5
    for i in range(n):
        try: r += str(v) + " "
        except NameError as e: r += type(e).__name__ + " "
        if i == 1: v = 7
        else: del v
        if i == 2: v = 1
    return r
try: print(h(1))
except NameError as e: print("h", e)
def many(xs: list[int]) -> str:
    big = [y for x in xs if (y := x * 2) > 4]
    return f"{big} {y}"
print(many([1, 2, 3]))
try: print(many([]))
except NameError as e: print(e)
def setter():
    global late
    late = 9
setter()
print(late)
del late
try: print(g(), late)
except NameError as e: print(e)
total = [m for z in [1, 2] if (m := z + 1)]
print(total, m)
