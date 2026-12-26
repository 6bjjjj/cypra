class AppError(Exception):
    pass
def f(x):
    if x == 0:
        raise ValueError("zero")
    if x == 1:
        raise KeyError("one")
    if x == 2:
        raise AppError("two")
    return 10 // (x - 3)
for i in range(5):
    try:
        print(f(i))
    except ValueError as e:
        print("value", e)
    except (KeyError, IndexError):
        print("key")
    except ZeroDivisionError:
        print("div")
    except Exception as e:
        print("other", e)
    else:
        print("fine")
    finally:
        print("fin", i)
def g():
    try:
        return "ret"
    finally:
        print("cleanup")
print(g())
def h():
    out = []
    for i in range(4):
        try:
            if i == 1: continue
            if i == 3: break
            out.append(i)
        finally:
            out.append(100 + i)
    return out
print(h())
try:
    [1, 2][5]
except IndexError as e:
    print("index")
try:
    {"a": 1}["b"]
except KeyError as e:
    print("missing", e)
try:
    int("abc")
except ValueError as e:
    print(e)
n = 0
try:
    n = 1
    raise RuntimeError("x")
except RuntimeError:
    n += 10
print(n)
def nested():
    try:
        try:
            raise ValueError("inner")
        except ValueError:
            raise RuntimeError("outer")
        finally:
            print("f1")
    except RuntimeError as e:
        return str(e)
print(nested())
class Res:
    def __enter__(self):
        print("enter")
        return self
    def __exit__(self, a=None, b=None, c=None):
        print("exit")
try:
    with Res() as r:
        print("body")
        raise AppError("boom")
except AppError as e:
    print("caught", e)
