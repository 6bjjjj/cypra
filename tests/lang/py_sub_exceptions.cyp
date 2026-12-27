# The runtime raises exceptions of classes that the program never names: they answer isinstance and the special methods of a program that gives its own exceptions some.
class Quiet(Exception):
    def __bool__(self) -> bool: return False
    def __eq__(self, o: object) -> bool: return True
    def __hash__(self) -> int: return 1
    def __format__(self, spec: str) -> str: return "quiet"
    def note(self) -> str: return "noted"
def run(k: int, xs: list[int]) -> int:
    if k == 0: return 1 // len(xs)
    if k == 1: return xs[5]
    if k == 2: return int("x")
    if k == 3: raise Quiet("q")
    return {"a": 1}["b"]
seen: set[Exception] = set()
for k in range(5):
    try: run(k, [])
    except Exception as e:
        print(bool(e), e == e, f"{e}", hasattr(e, "note"), e == Quiet("x"), type(e).__name__, isinstance(e, ArithmeticError), isinstance(e, LookupError))
        seen.add(e)
print(len(seen))
try: open("no such file of this test")
except Exception as e: print(isinstance(e, OSError), isinstance(e, ValueError))
