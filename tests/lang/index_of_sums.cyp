# xs[a + b] has one test for the sum and the index together (cgen/steps.rs): the same element, or the same error, as with two of them.
class Row:
    def __init__(self, n: int) -> None:
        self.cells: list[int] = [k * 10 for k in range(n)]
        self.fixed: list[int] = [7, 8, 9]

EDGE = [0, 1, 2, 3, 4, 5, -1, -2, -3, -4, -5, -6, 9223372036854775807, 9223372036854775806, 9223372036854775804, 9223372036854775552,
        -9223372036854775807 - 1, -9223372036854775807, -9223372036854775804, -9223372036854775552, 4611686018427387904, -4611686018427387904, 4611686018427387903]

def after(xs: list[int], a: int) -> int: return xs[a + 1]
def before(xs: list[int], a: int) -> int: return xs[a - 1]
def turned(xs: list[int], a: int) -> int: return xs[2 - a]
def masked(xs: list[int], a: int, b: int) -> int: return xs[a + (b & 255)]
def masked_less(xs: list[int], a: int, b: int) -> int: return xs[a - (b & 255)]
def wide(xs: list[int], a: int, b: int) -> int: return xs[a + b]
def wide_less(xs: list[int], a: int, b: int) -> int: return xs[a - b]
def far(xs: list[int], a: int) -> int: return xs[a + 4611686018427387904]
def far_less(xs: list[int], a: int) -> int: return xs[a - 9223372036854775807]
def three(xs: list[int], a: int, b: int) -> int: return xs[a + (b & 3) - 2]
def store(xs: list[int], a: int) -> int:
    xs[a + 1] = 99
    return sum(xs)
def add_to(xs: list[int], a: int) -> int:
    xs[a - 2] += 5
    return sum(xs)
def octets(xs: list[u8], a: int) -> int: return int(xs[a + 1])
def octet_store(xs: list[u8], a: int) -> int:
    xs[a - 1] = 3
    return sum([int(x) for x in xs])
def pair(xs: tuple[int, ...], a: int) -> int: return xs[a + 1]
def field(r: Row, a: int) -> int: return r.cells[a + 1] + r.fixed[a - 1]
def field_store(r: Row, a: int) -> int:
    r.fixed[a + 1] = 1
    r.cells[a - 1] = 2
    return sum(r.fixed) + sum(r.cells)
def rows(xs: list[list[int]], a: int) -> int: return xs[a + 1][a - 1]
def text(s: str, a: int) -> str: return s[a + 1]

grown = [1, 2, 3]
def push() -> int:
    grown.append(len(grown) + 1)
    return len(grown)
def called(a: int) -> int: return grown[push() - a % 7]       # the call changes the length before it is read

def show(name: str, f):
    out: list[str] = []
    for a in EDGE:
        try: out.append(str(f(a)))
        except OverflowError as e: out.append("O:" + str(e))
        except IndexError as e: out.append("I:" + str(e))
    print(name, out)

for n in (0, 1, 3, 5):
    xs = list(range(100, 100 + n))
    print("--", n)
    show("after", lambda a: after(xs, a))
    show("before", lambda a: before(xs, a))
    show("turned", lambda a: turned(xs, a))
    show("far", lambda a: far(xs, a))
    show("far_less", lambda a: far_less(xs, a))
    show("store", lambda a: store(xs[:], a))
    show("add_to", lambda a: add_to(xs[:], a))
    show("octets", lambda a: octets([u8(k) for k in range(n)], a))
    show("octet_store", lambda a: octet_store([u8(k) for k in range(n)], a))
    show("pair", lambda a: pair(tuple(xs), a))
    show("field", lambda a: field(Row(n), a))
    show("field_store", lambda a: field_store(Row(n), a))
    show("rows", lambda a: rows([xs[:] for k in range(n)], a))
    show("text", lambda a: text("abcde"[:n], a))
    for b in (0, 1, 255, 256, -1, -256, 9223372036854775807, -9223372036854775807 - 1):
        show(f"masked {b}", lambda a: masked(xs, a, b))
        show(f"masked_less {b}", lambda a: masked_less(xs, a, b))
        show(f"wide {b}", lambda a: wide(xs, a, b))
        show(f"wide_less {b}", lambda a: wide_less(xs, a, b))
        show(f"three {b}", lambda a: three(xs, a, b))
show("called", called)

# in loops: a walk to the left that comes round, and one that ends with an error in the middle, after some elements have been changed
def around(xs: list[int]) -> int:
    t = 0
    for i in range(len(xs)): t = t * 3 + xs[i - 1] - xs[i - 2]
    return t
def fill(xs: list[int], step: int) -> None:
    for i in range(10): xs[i + step] = i
print(around([5, 7, 11, 13]))
for step in (0, 3, -3, -8, 9223372036854775800):
    ys = [0] * 8
    try: fill(ys, step)
    except IndexError as e: print("IndexError", e)
    except OverflowError as e: print("OverflowError", e)
    print(step, ys)
def deep(xs: list[int], a: int) -> int:
    return xs[a + 1]                                          # the place in the error
try: deep([1], 9223372036854775807)
except OverflowError as e: print("last", e)
