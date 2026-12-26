# after "if isinstance(a, B): ..." the variable is an A again, not None
class A:
    x: int = 1
class B(A):
    y: int = 2
def use(a: A) -> int: return a.x
def f(a: A?, old: bool) -> int:
    k = 0
    if a is None: return 0
    if old and isinstance(a, B): k = 5
    return use(a) + k
print(f(B(), True), f(None, True), f(A(), True))
def g(a: A?, old: bool) -> int:
    k = 0
    if a is None: return 0
    if isinstance(a, B): k = 5
    return use(a) + k
print(g(B(), True), g(None, True), g(A(), True))
def h(old: bool) -> int:
    k = 0
    a: A? = None
    try: a = B()
    except ValueError as e: a = A()
    if a is None: return 0
    if old and isinstance(a, B): k = 5
    return use(a) + k
print(h(True), h(False))
