# The operators as functions, and itemgetter, attrgetter and methodcaller for key= and map().
#
#   from operator import itemgetter, attrgetter, mul
#   sorted(rows, key=itemgetter(1));  sorted(people, key=attrgetter("age"));  reduce(mul, xs, 1)
#
# The arguments of itemgetter and attrgetter must be literals when the elements are tuples or objects.

def add(a, b): return a + b
def sub(a, b): return a - b
def mul(a, b): return a * b
def truediv(a, b): return a / b
def floordiv(a, b): return a // b
def mod(a, b): return a % b
def pow(a, b): return a ** b
def matmul(a, b): return a @ b
def neg(a): return -a
def pos(a): return +a
def abs(a): return a if a >= 0 else -a
def inv(a): return ~a
def invert(a): return ~a
def and_(a, b): return a & b
def or_(a, b): return a | b
def xor(a, b): return a ^ b
def lshift(a, b): return a << b
def rshift(a, b): return a >> b
def not_(a): return not a
def truth(a) -> bool: return bool(a)
def eq(a, b): return a == b
def ne(a, b): return a != b
def lt(a, b): return a < b
def le(a, b): return a <= b
def gt(a, b): return a > b
def ge(a, b): return a >= b
def is_(a, b): return a is b
def is_not(a, b): return a is not b
def concat(a, b): return a + b
def contains(a, b): return b in a
def getitem(a, b): return a[b]
def setitem(a, b, c): a[b] = c
def delitem(a, b): del a[b]
def countOf(a, b) -> int: return sum(1 for x in a if x == b)
def indexOf(a, b) -> int:
    for i, x in enumerate(a):
        if x == b: return i
    raise ValueError("sequence.index(x): x not in sequence")

def itemgetter(i, j=None, k=None):
    if j is None: return lambda x: x[i]
    elif k is None: return lambda x: (x[i], x[j])
    else: return lambda x: (x[i], x[j], x[k])
def attrgetter(a, b=None, c=None):
    if b is None: return lambda x: getattr(x, a)
    elif c is None: return lambda x: (getattr(x, a), getattr(x, b))
    else: return lambda x: (getattr(x, a), getattr(x, b), getattr(x, c))
# methodcaller("strip")(s) is s.strip(); the name has to be a literal text in the call
struct _Missing: pass
def methodcaller(name: Literal, a=_Missing(), b=_Missing()):
    if isinstance(a, _Missing): return lambda x: getattr(x, name)()
    elif isinstance(b, _Missing): return lambda x: getattr(x, name)(a)
    else: return lambda x: getattr(x, name)(a, b)
def index(a) -> int: return int(a)
def call(f, *args, **kwargs): return f(*args, **kwargs)
def iadd(a, b):
    a += b
    return a
def isub(a, b):
    a -= b
    return a
def imul(a, b):
    a *= b
    return a
def ior(a, b):
    a |= b
    return a
def iand(a, b):
    a &= b
    return a
def ixor(a, b):
    a ^= b
    return a
