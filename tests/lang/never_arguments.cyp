# a call with an argument that always raises: the function is not entered
def boom(k: int): raise ValueError(f"boom {k}")
def id_(x): return x
def two(a, b): return (a, b)
def side(x: int) -> int:
    print("side", x)
    return x
def twice(f): return id_(f(1))
try: id_(boom(1))
except ValueError as e: print(e)
try: x = two(side(5), boom(2))
except ValueError as e: print(e)
try: y = twice(boom)
except ValueError as e: print(e)
g: fn(int) -> int = lambda k: id_(boom(k))
try: print(g(7))
except ValueError as e: print(e)
def boom2(k: int) -> int: raise ValueError(f"boom {k}")
h: fn(int) -> int = boom2
m: fn(int) -> int = boom
for f in [h, m]:
    try: print(f(8))
    except ValueError as e: print(e)
