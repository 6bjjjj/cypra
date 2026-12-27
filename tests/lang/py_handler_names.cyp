# `except E as e` ends the variable e: an older one is gone after the handler, for everybody who reads it, and a `del` in a `try` counts for the handler.
def older(k: int) -> str:
    e = "old"
    try:
        if k: raise ValueError("new")
    except ValueError as e: pass
    finally:
        try: print("in finally", e)
        except UnboundLocalError as x: print("gone in finally:", x)
    try: return e
    except UnboundLocalError: return "unbound"
print(older(0), older(1))
def rounds(e: str) -> None:
    for i in range(4):
        try: print(i, e)
        except UnboundLocalError: print(i, "gone")
        try:
            if i % 2 == 0: raise KeyError(i)
            e = f"set {i}"
        except KeyError as e:
            print("caught", e)
            if i == 2: continue
    try: print(e)
    except NameError as u: print("NameError", u)
rounds("param")
def leaves(k: int) -> str:
    err = "before"
    for i in range(3):
        try: raise ValueError(str(i))
        except ValueError as err:
            if k == i: break
            if k > 4: return f"{err}"
    try: return err
    except UnboundLocalError: return "left"
print(leaves(1), leaves(3), leaves(9))
def nested() -> None:
    try: raise ValueError("a")
    except ValueError as e:
        try: raise KeyError("b")
        except KeyError as e: print("inner", e)
        try: print(e)
        except UnboundLocalError: print("the outer e is gone, too")
nested()
def deleted() -> None:
    x = 1
    try:
        del x
        raise ValueError("x")
    except ValueError:
        try: print(x)
        except UnboundLocalError as u: print(u)
deleted()
def another() -> None:
    e = 1
    try: raise ValueError("q")
    except ValueError as e: pass
    e = 2
    print(e)
another()
def closure() -> tuple[str, str]:
    e = "seen"
    def show() -> str:
        try: return e
        except NameError as x: return "free: " + str(x)
    a = show()
    try: raise ValueError("z")
    except ValueError as e: pass
    return a, show()
print(closure())
err = "before"
def look() -> str:
    try: return err
    except NameError as x: return str(x)
print(look())
for i in range(2):
    try:
        if i: raise KeyError("k")
    except KeyError as err: print("caught", err)
    try: print(err)
    except NameError as x: print("NameError", x)
print(look())
err = "back"
print(look(), err)
n = 5
def number() -> int:
    try: return n
    except NameError: return -1
print(number())
try: raise ValueError("m")
except ValueError as n: pass
print(number())
size = [1, 2]
def length() -> int:
    try: return len(size)
    except NameError: return -1
print(length())
del size
print(length())
