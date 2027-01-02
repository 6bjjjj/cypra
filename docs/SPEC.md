# The Cypra language specification (v0.1)

Cypra reads like Python, is statically typed through whole-program inference, compiles
ahead of time to native code, and manages memory by itself. File extension: `.cyp`. Source is UTF-8.

Every program in this document is compiled and run by `python tests/docs.py`; a `text` block is the exact output.

## 1. Principles

1. **Annotations are optional.** An un-annotated function is a template, specialised per call-site type.
2. **No undefined behaviour in safe code** is the aim. Bounds, `None`, integer overflow, division, uninitialised variables and
   data races are compile errors or catchable exceptions, not silent corruption. C code is not
   looked into: what an `extern` function says about itself is believed (section 14).
3. **Pay for what you use.** `int` is a 64-bit register, `list[float]` is a flat `double*`, `struct` lives on the stack.
4. **Python spelling whenever the meaning matches**; a compile error with a hint when it does not. Section 16 lists what differs.

## 2. Lexical structure

Indentation-based blocks (spaces, or tabs, not mixed in one block), `#` comments, newlines ignored inside `()[]{}`,
`\` line continuation, `;` between simple statements. Identifiers may use any Unicode letters (`größe = 5` works).

Literals: `42`, `1_000_000`, `0xff`, `0b101`, `0o17`, `3.14`, `1e-9`, `"s"`, `'s'`, `"""multi"""`, `r"raw"`,
`f"{x:.2f}"`, `b"bytes"` (type `list[u8]`), `True`, `False`, `None`. Adjacent strings are joined.
Escapes: `\n \t \r \a \b \e \f \v \\ \' \" \xHH \uHHHH \UHHHHHHHH`, one to three octal digits (`\0`, `\033`) and backslash-newline; any other escape is an error.

Keywords: `and as assert break class continue def del elif else except False finally for from global if import in is lambda None
nonlocal not or pass raise return True try while with yield`. The words `match case type test parallel spawn struct enum trait extern`
have a meaning only where a statement needs them and are otherwise ordinary names.

## 3. Types

| Type | Meaning |
|---|---|
| `int` | signed 64-bit, overflow raises `OverflowError` |
| `i8 i16 i32 i64 u8 u16 u32 u64` | sized integers (`i64` is `int`) |
| `float`, `f32` | IEEE double / single (`f64` is `float`) |
| `bool`, `str` | `str` is immutable UTF-8, indexed by code point |
| `list[T]`, `dict[K, V]`, `set[T]` | reference types; dict and set keep insertion order. `bytes` is `list[u8]`; it prints as `b'...'`, and `list(b)`, `sorted(b)`, `set(b)` and `Counter(b)` hold ints |
| `tuple[A, B]` or `(A, B)` | immutable value type; `tuple[()]` is the empty one. The index is a constant (a module variable that is assigned once counts, too), or any `int` when all elements have the same type. `count`, `index`; `len(t) == 2` is decided while compiling |
| `tuple[T, ...]` | a tuple whose size is known only when the program runs: `tuple(xs)`, `*args`, `for col in zip(*rows)` |
| `T?` | optional: a `T` or `None` (also `T \| None`, `Optional[T]`) |
| `fn(A, B) -> R` | function value (also `Callable[[A, B], R]`) |
| `Iterator[T]` | result of a generator function |
| `Task[T]`, `Channel[T]`, `File` | see concurrency and I/O |
| `Never` | result of a function that always raises or exits |
| `ptr`, `cstr` | raw pointers, only for `extern` functions |

`list`, `dict`, `set` and `class` instances are references; numbers, `bool`, tuples and `struct`s are values. An `enum` cannot be changed, so
it makes no difference which of the two it is: small ones are stored in place, like a struct, recursive and large ones by reference.
Alias: `type Grid = list[list[int]]`. All elements of a list, set or dict have one type: `[1, 2.5]` is `list[float]`, a mix of subclasses is a
list of their common base. A list or dict with values of quite different types, `{"name": "Ali", "age": 30}`, is a `json.Value` (with or without
`import json`): it is indexed, looped over, compared and printed as in Python, and `isinstance(x, str)` finds out what an element is.
`points: list[Point] = json.loads(text)` reads a text directly into the types of the program; what does not fit raises `JSONDecodeError`.
`list[Dog]` is not a `list[Animal]`. The type of an empty `[]` or `{}` follows from its later use, also in other functions. When a field, global variable or
container without a written type gets values of a wider type later (`self.best = 0`, then `self.best = 0.5`), it has the wider type from the start.
Annotations that say less than the values do (`list`, `dict`, `Any`, `Callable`, `int | str`) are accepted and ignored.
Dict keys and set elements must be hashable values; a list is not.

### Complex numbers

`2 + 3j` and `complex(a, b)` make a `complex`, a value of two floats. `+ - * / **`, `==`, `abs()`, `z.real`, `z.imag`, `z.conjugate()`, `complex("1+2j")` and the formats
give the same digits as CPython 3.12; an int or float next to one becomes complex; division by zero raises `ZeroDivisionError`. The module `cmath` has the functions.

```python
import cmath
z = 3 + 4j
print(abs(z), z * 1j, z ** 2, 1 / z, cmath.sqrt(-1), f"{z:.1f}")
```
```text
5.0 (-4+3j) (-7+24j) (0.12-0.16j) 1j 3.0+4.0j
```

### Numeric rules
`/` always gives `float`; `//` and `%` floor like Python; dividing by zero raises `ZeroDivisionError`, also for floats. `**` on ints gives int; a
negative exponent raises `ValueError` unless it is a literal (`2 ** -1` is the float `0.5`). `int` widens implicitly to `float`; smaller ints widen to
`int`, but `u64` and `int` do not mix. Everything else is explicit: `int(x)`, `u8(x)`, `f32(x)` (out of range raises `OverflowError`), and `bool` only
becomes a number in arithmetic. Of floats, `x ** 2` is `x * x`, `x ** 0.5` the square root and `x ** -1` is `1 / x`, wherever the exponent comes from:
these are rounded correctly, while the general power (`pow` of the C library, which CPython calls) has another last digit in about 1 of 1200 results. A power of finite floats that is too large for a
float raises `OverflowError`, as in Python, while `x * x` is then `inf`. Arithmetic on two values of one sized type stays in that type and raises when it does not fit. `+% -% *%` wrap around on
overflow. `& | ^ ~ << >>` as in Python; shifting by a negative amount raises, and so does `<<` on `int` when bits are lost. On 8 and 16 bit
integers `<<` gives an `int`; on wider sized integers it drops the high bits and the count must be below the width.
Integer literals adapt: `total = 0` followed by `total += 0.5` makes `total` a `float`. So does the name of a constant of a module next to a sized
number: after `SIZE = 4096` at the top level, never assigned again and without a type, `x % SIZE` is an `u32` for an `u32` x.

```python
big = 9223372036854775807
small: u8 = 200
print(7 / 2, -7 // 2, -7 % 3, 2 ** 10, 2 ** -1, big +% 1, small *% 2, small << 1, u32(1) << 31)
for f in [lambda: str(big + 1), lambda: str(u8(big)), lambda: str(small + small), lambda: str(1.0 / 0.0)]:
    try: print(f())
    except Exception as e: print(repr(e))
```
```text
3.5 -4 2 1024 0.5 -9223372036854775808 144 400 2147483648
OverflowError('integer overflow')
OverflowError('integer overflow')
OverflowError('integer overflow')
ZeroDivisionError('float division by zero')
```

## 4. Variables

Assignment declares. A variable has one type; re-assigning it with another type after the block that declared it has finished, or
later in the same block, starts a new variable (`x = input(); x = int(x)` is fine, also for a parameter). Inside a loop, or in another branch
of the same statement, it stays the same variable and the types must agree (`int` widens to `float`, `T` to `T?`, a class to a common base).
Reading a variable that may be unassigned is a compile error, except for one that a loop assigns (`for x in xs: last = x`, and `x` itself): it is checked at run time,
where `NameError` or `UnboundLocalError` is raised as in Python. The target of a `for` loop may have had another type before the loop. It is a new variable then:
when such a loop has no round, reading it raises `UnboundLocalError`, where Python still has the value from before.
Annotations: `xs: list[int] = []`. Destructuring: `a, b = b, a`, `first, *rest = xs`, `for k, v in d.items()`; a list of the wrong length raises
`ValueError`, a tuple of the wrong size is a compile error.
Module-level variables are globals; functions read them freely and need `global x` to rebind them. `del x` ends a variable.
A loop over a dict or set whose keys change meanwhile raises `RuntimeError`, also when their number stays the same, where CPython goes on in an order that it does not promise.

```python error
import random
if random.random() < 0.5: x = 1
print(x)
```
```text
error: 'x' may be used before it is assigned
hint: assign it on every path, for example before the 'if' or loop
```

## 5. Functions

```python
def area(w, h=1):                 # template: works for int, float, ...
    return w * h
def clamp[T](x: T, lo: T, hi: T) -> T:
    return max(lo, min(x, hi))
def total(*xs: int, scale=1) -> int:       # xs: tuple[int, ...]
    return sum(xs) * scale
def empty[T]() -> list[T]: return []

print(area(3, 4), area(2.5), clamp(5, 1, 3), clamp("m", "a", "f"), total(1, 2, scale=10), total(*[4, 5]), empty[int]())
```
```text
12 2.5 3 f 30 9 []
```
A template is checked for the types of each call, so one that is never called is not checked; a function whose parameters are all annotated always is.
`def f[T: Bound](...)` accepts a bound as documentation. All `return`s need one common type, or `T` and `None`, which gives `T?`: an explicit `return None`, or an
end that is reached without a `return`. With a written result type every path must return a value. Default values are evaluated at each call that needs them (no shared mutable default).
Defaults of nested functions and lambdas are evaluated when the function is created (`lambda x, i=i: ...`). Keyword arguments work. Parameters after
`*xs` can only be passed by name; a bare `*` or `/` is accepted but not enforced. `f(1, *xs)`: the elements of `xs` fill the parameters in turn, what is left goes to
`*args`, and a list that is too short or too long raises Python's `TypeError`. `def f(*args, **kwargs)` works for functions that pass them on, look at them by a
literal name or loop over them: a copy of `f` is made for the shape of every call. In `for k, v in kwargs.items()` each value has its own type, also objects beside numbers and texts. Any function or class can be a decorator: `@d` above `def f` is `f = d(f)`. `f.__name__` and `f.__doc__` exist.

**Templates and values.** `True`, `False` and `None` given as literals are known while a template is checked, also when it passes them on: with
`def total(xs, axis=None): return inner(xs, axis)`, the branch `if axis is None:` of `inner` decides which code exists, so the two branches may return different
types. The same goes for numbers and texts that the body needs, as the index of a tuple or the name in `getattr(x, name)`. `static_error("text")` in a branch that must not be
reached for the types of a call gives a compile error with this text: `if isinstance(x, str): static_error(f"mean() does not work with {type(x)}")`.

**Function values.** Functions, lambdas, methods (`a.move`, `Animal.speak`) and the methods of built-in objects (`xs.append`, `str.upper`) are
values. Un-annotated functions may meet in a list, a dict, a conditional expression or several `return`s; they then get the type of the calls.
`max(d, key=d.get)` works. Nested functions and lambdas capture variables by reference; `nonlocal x` allows rebinding. A nested function may use names that get their
value after it, also other nested functions that call it back.

```python
def counter():
    n = 0
    def inc():
        nonlocal n
        n += 1
        return n
    return inc
c = counter()
c()
ops = {"add": lambda a, b: a + b, "mul": lambda a, b: a * b}
ages = {"Ali": 30, "Sara": 25}
seen: list[int] = []
add = seen.append
add(7)
print(c(), ops["mul"](2, 3), max(ages, key=lambda k: ages[k]), list(map(str.upper, ["a", "b"])), seen)
```
```text
2 6 Ali ['A', 'B'] [7]
```

**Generators.** A function containing `yield` returns `Iterator[T]`; `yield from xs` works; `yield` is a statement, not an expression, and there is no `send`.
`g.close()` raises `GeneratorExit` where the generator waits, so that its `finally` and `with` blocks run, `g.throw(e)` raises `e` there. A `for` loop over a call
(`for x in numbers():`) closes the generator when the loop is left early, and any other is closed when the last loop, call or variable that uses it is done with it, also inside of `map` and `zip`. One that an object, a list or a closure holds, or that has two names, has to be closed with `close()`. `yield from it` hands on what `throw()` and `close()` do.
A generator expression is a lazy generator too. As in Python, it evaluates its first iterable when it is created and reads the other
variables it uses when it runs: `g = (k * i for i in xs)` followed by `k = 10` sees 10. A `:=` inside assigns the variable of the function.

```python
def numbers():
    try:
        i = 0
        while True:
            yield i
            i += 1
    finally: print("closed")
def main():
    k, ys = 10, [1, 2]
    g = (y * k for y in ys)
    k = 0
    ys.append(3)
    print(list(g))
    for x in numbers():
        if x > 4: break
        print(x, end=" ")
    it = iter([1])
    print(next(it), next(it, -1), next(it, None))
```
```text
[0, 0, 0]
0 1 2 3 4 closed
1 -1 None
```

## 6. Classes, structs, traits, enums

```python
class Animal:                     # reference type, single inheritance, virtual methods
    name: str
    legs: int = 4                 # generated constructor Animal(name, legs=4) unless __init__ exists
    def speak(self) -> str: return "..."
class Dog(Animal):
    def speak(self): return f"{self.name}: woof"

struct Vec2:                      # value type: copied, stored inline in lists
    x: float
    y: float
    def __add__(self, o: Vec2) -> Vec2: return Vec2(self.x + o.x, self.y + o.y)

trait Shape:                      # interface; methods without a body are required
    def area(self) -> float
    def describe(self): return f"area {self.area()}"
class Sq(Shape):
    side: float
    def area(self): return self.side ** 2

enum Expr:                        # tagged union, may be recursive
    Num(value: int)
    Add(left: Expr, right: Expr)
    Zero
    def size(self) -> int:
        match self:
            case Add(l, r): return l.size() + r.size()
            case _: return 1

class Stack[T]:
    items: list[T] = []
    def push(self, x: T): self.items.append(x)
    def pop(self) -> T: return self.items.pop()

animals = [Dog("Rex"), Animal("Tom", legs=2)]
print(animals, [a.speak() for a in animals])
a = Vec2(1, 2)
b = a
b.x = 9
print(a, b, a + b == Vec2(10, 4), Sq(2).describe())
e = Expr.Add(Expr.Num(1), Expr.Zero)
print(e, e.size(), e == Expr.Add(Expr.Num(1), Expr.Zero))
s = Stack()                       # the type argument follows from the use; Stack[str]() gives it
s.push("a")
print(s)
```
```text
[Dog(name='Rex', legs=4), Animal(name='Tom', legs=2)] ['Rex: woof', '...']
Vec2(x=1.0, y=2.0) Vec2(x=9.0, y=2.0) True area 4.0
Expr.Add(Expr.Num(1), Expr.Zero) 2 True
Stack[str](items=['a'])
```
**Fields** are declared in the class body, or created by `self.x = ...` in any method; without annotations their types follow from all uses.
A field without a type, and in a `.py` file every field, gets a default value that could change (a call, or a variable that is assigned again) once, when the class is made; a field with a type in a `.cyp` file gets it anew for every object. `__init__` must set every declared field without a default on each path (compile error).
Other fields may be missing, as attributes in Python: one that only another method sets, one that `__init__` sets on some paths or after it
hands out `self`, one removed by `del obj.x`, one that the program assigns from outside of an ordinary class of its own (`p.grad = 0.0`), and
one that a method reads (`self.size`) while only methods of subclasses set it, unless a subclass declares it without a value.
Reading it before it has a value raises `AttributeError`; `hasattr`, `getattr(obj, "x", default)`, `setattr` and `delattr` with a literal name
work on it. Such a field has a hidden flag (none when its value is a pointer that cannot be None); a field that `__init__` always sets costs nothing.
**Class attributes** belong to the class: names that are assigned through it (`Account.count += 1`, `cls.count = 0`), that have a mutable value and are never assigned on an
object (`DELTAS = [(1, 2), (2, 1)]`), or that are marked `ClassVar`. All others are fields with a default. A class may be defined inside of a class (`Outer.Inner`)
or function; it cannot use the variables of the function.
**Methods**: `@staticmethod`; `@classmethod` (`cls` is the class of the call: `cls(...)`, `cls.count`), `@property` with `@x.setter`, `@abstractmethod` (creating an object of a class that
lacks one raises `TypeError`), `@override`.

**Inheritance.** One base class and any number of traits: `class C(Base, A, B)`. `super().m()` calls the parent. An override must accept
what the calls through the base class pass; it may have further parameters with defaults and default values of its own. Its result must fit the one of the base. Structs neither inherit nor implement traits, but
fit any un-annotated parameter whose operations they support. A struct cannot contain itself (a class can). `isinstance(x, Dog)` narrows `x`.

**Structs** are copied by assignment, argument passing and `for x in structs`; `vs[0].x = 5` and `o.pos.x = 5` change the stored one.
So do a property, an index and a method that return a part of something (`return self.hidden`): `o.pos.x = 5` and `m[0].grow(2)` change that part, once and in Python's order. A
result that is no part of anything (`return Vec2(1, 2)`, `return v` of a variable) or that a subclass may override is a copy, and a change of it is a compile error.
**Enums**: `Expr.Zero`, a variant without payload, is a plain value. Payloads are read with `match` and cannot be changed. Generic: `enum Result[T]:`.
Enums are compared with `==`; whether `is` holds for two equal ones is not defined.
**Small classes that never change** cost no more than structs. When no field of a class is assigned outside of its `__init__`, nothing asks for the identity of its objects (`is`, `id()`, `==` without
`__eq__`) and it has neither a base class nor a subclass, the compiler keeps its objects where structs live: in registers and inside of lists. The program cannot tell the difference. The limit is 48 bytes for objects
that lists, dictionaries or other objects hold, and 128 for others; numbers count 8 bytes, a `str` 16.
**From Python**: `class Color(Enum): RED = 1` (also `IntEnum`, `StrEnum`, `auto()`) with `Color.RED.name`, `.value`, `Color(1)`, `Color["RED"]` and `for c in Color`;
`Point = namedtuple("Point", "x y")` and `class Point(NamedTuple)`; `@dataclass` with `order=`, `frozen=`, `eq=`, `repr=`, `kw_only=`, `field(default_factory=list, init=, repr=, compare=)` and
`__post_init__` (every class without `__init__` has the generated constructor and `repr` anyway; `==` compares the fields only with `@dataclass`).

```python
from dataclasses import dataclass, field
from enum import Enum
class Color(Enum):
    RED = 1
    GREEN = 2
@dataclass(order=True)
class Item:
    price: float
    name: str = field(compare=False)
    tags: list[str] = field(default_factory=list, compare=False)
class Shop:
    count = 0
    def __init__(self, items):
        self.items = items
        Shop.count += 1
    @classmethod
    def empty(cls): return cls([])
print(Color.RED, Color(2).name, [c.value for c in Color], sorted([Item(2, "b"), Item(1, "a")])[0], Item(1, "x") == Item(1, "y"))
Shop([Item(1, "a")])
print(len(Shop.empty().items), Shop.count)
```
```text
Color.RED GREEN [1, 2] Item(price=1.0, name='a', tags=[]) True
0 2
```

**Methods with a special meaning**
`__init__ __str__ __repr__ __format__ __hash__ __bool__ __len__ __int__ __float__ __abs__ __neg__ __pos__ __invert__ __call__ __iter__ __next__ __reversed__
__contains__ __getitem__ __setitem__ __delitem__ __enter__ __exit__ __eq__ __ne__ __lt__ __le__ __gt__ __ge__ __add__ __sub__ __mul__ __truediv__
__floordiv__ __mod__ __pow__ __matmul__ __and__ __or__ __xor__ __lshift__ __rshift__`, the reflected operators (`__radd__` ...) and the in-place ones
(`__iadd__` ...). `!=` follows from `__eq__`; `<=`, `>` and `>=` follow from `__lt__`; `1 < x` tries `x.__gt__(1)`; `in` uses
`__contains__`, then `__iter__`; truth uses `__bool__`, then `__len__`.
`==` of classes is identity unless `__eq__` exists; structs, enums, tuples and collections compare by value. A class with `__eq__` needs `__hash__` to be a
dict key. Ordering needs `__lt__`, except for numbers, strings, tuples and lists. Every type prints readably by default: `Dog(name='Rex', legs=4)`.

## 7. Control flow

`if/elif/else`, `while/else`, `for/else`, `break`, `continue`, `x if c else y`, comprehensions (list, set, dict,
generator expressions), `:=`, `assert cond, "msg"`, chained comparisons, slices with step, also as targets of assignment and `del`.
`a or b` gives one of its operands as in Python, so both need one type. The result of a comparison that is not used is an error (`x == 1` for `x = 1`).

```python
enum Expr:
    Num(value: int)
    Add(left: Expr, right: Expr)
    Zero
def value(e: Expr) -> int:
    match e:
        case Expr.Num(v): return v           # bare `Num(v)` also works when the subject is an Expr
        case Add(l, r) if l is r: return 2 * value(l)
        case Add(l, r): return value(l) + value(r)
        case Zero: return 0
def kind(x: (int, str)) -> str:
    match x:
        case (0, _): return "zero"
        case (1 | 2 | -3, "a" | "b"): return "small"      # literals, alternatives
        case (n, _) as whole if n < 0: return f"negative {whole}"
        case _: return "other"
def shape(xs: list[int]) -> str:
    match xs:
        case []: return "empty"
        case [x]: return f"only {x}"
        case [first, *rest]: return f"{first} and {len(rest)} more"
        case _: return "never"
n = Expr.Num(4)
print(value(Expr.Add(n, n)), kind((0, "q")), kind((-3, "a")), kind((-1, "")), shape([]), shape([1, 2, 3]))
```
```text
8 zero small negative (-1, '') empty 1 and 2 more
```
Patterns are also `None`, `Dog(legs=3)` for classes, and `Err(reason=r)`. Without field names, a pattern mentions every payload value. A `match` over an enum, bool or optional
must be exhaustive, checked at compile time; over other types a value without a case does nothing. A list counts as covered by `case _` or `case [*xs]`.

```python error
enum Color:
    Red
    Green
def name(c: Color) -> str:
    match c:
        case Red: return "red"
print(name(Color.Red))
```
```text
error: this match does not handle Green
hint: add the missing case, or 'case _:'
```

## 8. None safety

A plain `T` is never `None`. A value may be `None` without the program having written so: `best = None` with `best = 5` later, `[None] * n`, a parameter without
annotation, `d.get(k)`. Such a value is used as in Python: it is tested where it is used, and `None` raises Python's `AttributeError` or `TypeError`.
`cypra check --explain` lists these places.

A `T?` that the program wrote (`x: Node?`, `Optional[Node]`, `-> int | None`) must be checked before use, or the program is not compiled: `if x is not None:`, `if x:`, `while node:`, `assert`,
early `return`, `and`/`or`/`not` all narrow. Also: `x!` (value or raise `NoneError`), `x?.f` (`None` if `x` is), and
`x ?? default`. A variable stays narrowed through a loop when every assignment in the loop keeps it non-`None`. Fields (`a.x`) are narrowed too; if another
function sets them to `None` in between, the next use raises `NoneError`. An element (`xs[0]`) or a call is not: store it, or write
`if (v := d.get(k)) is not None:`.

```python
class Node:
    v: int
    next: Node? = None
def length(n: Node?) -> int:
    k = 0
    while n:
        k += 1
        n = n.next
    return k
x = Node(1, Node(2))
print(length(x), x.next!.v, x.next?.next?.v, (x.next?.next?.v) ?? -1)
best: int? = None
for v in [3, 9, 4]:
    if best is None or v > best: best = v
if best is not None: print(best + 1)
try: print(x.next!.next!.v)
except NoneError as e: print(repr(e))
```
```text
2 2 None -1
10
NoneError('value is None')
```

## 9. Errors

`raise ValueError("msg")`, `raise ... from e` (the cause is not kept), a bare `raise` inside `except`, `try/except E as e/except (A, B)/else/finally`,
`with open(p) as f:`. `return` is not allowed in a `finally` block. The hierarchy is rooted at `BaseException`:

    Exception: ValueError  LookupError (IndexError KeyError)  ArithmeticError (ZeroDivisionError OverflowError)  TypeError  NoneError
        AttributeError  NameError (UnboundLocalError)  RuntimeError (NotImplementedError)  OSError (FileNotFoundError)  AssertionError
        MemoryError  EOFError  StopIteration
    SystemExit  KeyboardInterrupt  GeneratorExit

(`PythonError` belongs to an interface to Python that is not finished.) An exception has one text, `e.message`; `str(e)` returns it, and it is `""` when none was
given. A value that is no text, or several values, are kept as the text that Python would print: `ValueError("bad", 5)` prints as `('bad', 5)`; `e.args` holds the text.
For a `KeyError` it is `repr(key)`, as in Python. Exceptions that the language raises itself have the text of CPython 3.12 (`list index out of range`); what Cypra knows
in addition is only in the report of an exception that nobody catches: `IndexError: list index out of range (index 5, length 3)`. User exceptions subclass `Exception` and may add fields: `class ParseError(ValueError): line: int = 0`.

An uncaught exception prints its place, the source line and the message to standard error, and the program ends with status 1. `cypra run` adds the calls in the
program that led there, as far as the optimised code still knows them (`called from area (shop.cyp:9)`); with `--debug` the complete call stack comes first. A failed `assert` without a message shows the values of both sides.

```python raises
def check(age: int):
    assert age >= 18
check(7)
```
```text
program.cyp:2:5:
    assert age >= 18
AssertionError: age >= 18  (left: 7, right: 18)
```
`exit(code=None)`, `quit`, `sys.exit` and `raise SystemExit(code)` are the same: `finally` blocks run and a bare `except:` or `except SystemExit` catches it, `except Exception` does not.
When nobody catches it, `None` ends the program with status 0, a number with that status, and anything else is printed to standard error, with status 1. `e.code` is what was given, as a
`json.Value`, because only the running program knows whether it is a number, a text or `None`. In a `threading.Thread` it ends the thread only.
Ctrl+C raises `KeyboardInterrupt` in the main thread, at the next place where it waits (`time.sleep`, `input`, `join`, a lock, queue, channel, socket, child process
or pipe), which ends at once, and in a loop that makes objects; so `except KeyboardInterrupt:`, `finally:` and `with` work. A loop that only calculates never looks: after
two seconds (more on a computer that gives it little time, 15 at most), or when Ctrl+C is pressed again, the program ends without them. If nobody catches it, the program ends as in Python (killed by SIGINT, on Windows with status
0xC000013A); closing the console and Ctrl+Break count as Ctrl+C. `signal.signal(signal.SIGTERM, f)` calls `f(number, None)` at the places where the main thread waits;
`asyncio.run` cancels its coroutine first.
`RecursionError` (the stack is full) cannot be caught: the program ends with a message and status 1, without running `finally` blocks. Where data decides how deep the library goes
(the text of nested values, `json`), a `RuntimeError` comes before the stack is full. Functions of the program that go as deep as the data of a visitor need a limit of their own.

`with` works for any class with `__enter__` and `__exit__`, and leaving the block by an exception, `return` or `break` calls `__exit__` too. `__exit__` takes no
parameters, or three as in Python: the name of the exception's type, the exception and `None`, or three times `None`; when it returns `True` the exception is dropped.
`contextlib` has `contextmanager`, `suppress`, `closing` and `nullcontext`.

```python
class Step:
    name: str
    def __enter__(self): return self
    def __exit__(self, t, value, trace): print("leaving", self.name, t is None)
def f():
    with Step("a") as a, Step("b"):
        print("in", a.name)
        raise KeyError("k")
try: f()
except (IndexError, KeyError) as e: print(e, repr(e))
```
```text
in a
leaving b False
leaving a False
'k' KeyError('k')
```

## 10. Memory

Precise-heap, conservative-stack mark-sweep collector, one heap per thread. Cycles are collected. Nothing runs when an object is freed (no `__del__`): use `with`.
There is no `unsafe`; the only way out of the guarantees is `extern`.

## 11. Concurrency without data races

* `parallel for x in xs:` runs iterations on all cores (the environment variable `CYPRA_THREADS=n` limits the threads); `range`, lists, `enumerate` and the like work as sources. The compiler rejects a body that could race:
  outer variables are read-only except reductions (`total += e`, `*=`, `&=`, `|=`, `^=`) and element writes `out[i] = v` at the loop index, where `v` holds no
  references (numbers, but no `str`). Of a list written this way only the element at the loop index and `len` may be read. Changing any other object that existed
  before the loop, calling a function value, `break`, `return` and `spawn` are errors; objects created inside the loop are free. The result of reductions does
  not depend on the number of cores. An exception in an iteration ends the loop and is raised after it.
* `ys = parallel [f(x) for x in xs]` collects results of any type, in order. It has one `for` and no `if`.
* If the written list is used in the loop under another name, the loop raises `RuntimeError` before it starts. If it can be reached *through another object*, or through a
  global variable that a function reads which the loop calls (`row = grid[0]`, and the loop reads `grid`), the loop runs its iterations in order on one thread, with the
  result of the ordinary loop. This is looked at before the loop starts. The same happens when the loop writes `out[i]` and goes from a negative `i` beyond 0: `out[-1]` and
  `out[len(out) - 1]` are one element. A loop that runs in order for one of these reasons says so on standard error, once, with its line and the reason (not the loops of the library
  and those for the graphics card); `CYPRA_NOTES=off` turns that off, and `cypra check --explain` lists beforehand which loops may do it, and when. A loop inside of another parallel
  loop, or one that begins while another thread runs one, also stays on one core; nothing is said then.
* C code is not looked into. An `extern` function belongs to one thread until its declaration says `threadsafe` (section 14): a call of it in parallel code is a compile error, also
  when a function in between makes the call. A C function that gets a function value counts as calling it, also when the function is in a list or an object, or is what another function gives back. An address (`ptr`) leads to its list wherever it goes, so changes through it are
  changes of that list; it cannot be sent to another thread, which might use it after the list has ended. The library declares its own C functions in the same way. Whether the word is true is not checked. A loop on the graphics card with
  `@gpu(races=True)` gives up the check by its own word.
* What is there once for the whole process, such as `os.environ`, the working directory and standard output, may be used by every thread. The runtime or the system puts the uses in
  order; which thread comes first is open.
* `t = spawn f(a, b)` runs `f` on a new thread with its own heap: arguments, captured variables and result are deep-copied. `t.join()` returns the result
  or re-raises; `t.done()` asks. Spawned code may read a global only when it is a constant: assigned once, before the task starts, and neither
  the variable nor an object that it leads to changes while the task may be running, under whatever name. Everything else is a compile error; so are some programs of which the
  compiler cannot tell (it does not ask whether a task has ended by then): pass the value as an argument. Files or running generators cannot be sent. The program ends with its main thread: a task that was never joined is cut off, and its exception is reported when the program ends.
  `sys.exit()` in a task ends the program, too, but without the functions of `atexit`: they belong to the main thread.
* `ch = Channel[int](capacity)` (default 64); `ch.send(v)` waits while it is full, `ch.recv() -> T?` (`None` once closed and drained), `ch.try_recv() -> T?` (`None` when nothing is waiting), `len(ch)` (messages waiting), `ch.close()`,
  `for v in ch`. Sending on a closed channel raises `RuntimeError`.
* The threads of `threading`, `queue`, `concurrent.futures` and `asyncio` share all objects, as in Python. They take turns on one core: another one runs only while one waits (`sleep`, `join`,
  a queue, a lock, an event, a socket, `await`). So when several of them do `xs.append(v)`, `d[k] += 1` or `o.n += 1`, nothing is lost and no object is ever half changed, also without a lock.
  After a wait everything that others can reach may be different: `o.n += f()` with an `f` that waits forgets what others added meanwhile, as in Python.
  Use `spawn` and `parallel for` for work on all cores; they share nothing, or refuse to compile.
* `cypra run --cores` runs ordinary loops and comprehensions on all cores by themselves, without any change of the program: those whose iterations provably do not
  depend on one another. The result is that of the ordinary loop, floats included to the last bit; the first error of the program's order is raised, and nothing
  that later iterations did can be seen. What has to happen in order (printing, sums of floats, filling a dict, `break`) stays on the program's thread, which gets
  the values from the other ones. Whether it pays is measured at run time: short loops stay as they are, and so do all loops
  while other programs keep the processors busy. The number of threads follows the processors that the program may use and the limits of a container. With one core, `CYPRA_THREADS=1` or `--debug` no loop is
  shared. `--explain` does the same and prints a line for every class and every loop, such as `blur.cyp:24: one core: the compiler cannot tell whether two rounds use the same
  place of the list`; `cypra check --explain` only prints them. Unlike in a `parallel for`, an unsuitable loop is no error.

```python
squares = [0] * 1000
total = 0
parallel for i in range(1000):
    squares[i] = i * i
    total += i
print(total, squares[999], parallel [f"<{x}>" for x in range(3)])

def produce(ch: Channel[str], n: int) -> int:
    for i in range(n): ch.send(f"item {i}")
    ch.close()
    return n
ch = Channel[str](10)
t = spawn produce(ch, 2)
for s in ch: print(s)
print(t.join())
```
```text
499500 998001 ['<0>', '<1>', '<2>']
item 0
item 1
2
```
```python error
items: list[int] = []
parallel for i in range(10): items.append(i)
```
```text
error: data race: 'append' changes a list that other threads can see inside a parallel loop
```

## 12. Modules

`import geometry`, `import geometry as g`, `from geometry import area, Point as P`, `from geometry import *`. `a.b` maps to `a/b.cyp`; there is no `__init__` file
and no relative import. The search order is the importing file's directory, the entry file's directory, then the standard library. Module top-level code runs once,
dependencies first; modules cannot import each other in a circle. Names starting with `_` are not importable by `from`. A module's variables can be read from outside
but only its own functions assign them. `import` belongs at the top level of a file.
`__name__` is `"__main__"` in the entry file and the module's name elsewhere; `__file__` is the path of the source.
If the entry file defines `main()` with no parameters and never calls it, it is called at the end (its result is ignored).

**Files that end in `.py`** are programs that somebody wrote for Python, and what Python only decides when the program runs is decided then here, too:

* `main()` runs only if the program calls it.
* An annotation is a comment: one that the program itself contradicts (`next: Node = None`, a function `-> int` that returns `None`, `f("a")` for `def f(x: int)`) is
  ignored instead of being an error.
* A value that may be `None` never has to be checked before use, whatever the program wrote (section 8), and a variable or field that has no value yet raises
  `UnboundLocalError`, `NameError` or `AttributeError` where it is used.
* An operator on values that have nothing in common (`1 + "a"`, `"a" < 1`) raises Python's `TypeError` when it is reached; `==` between them is `False`.
* `type(x)` is a value that prints as `<class 'int'>`; in other files it is the name as a text.

`import` works in both kinds of files.

```python file=geometry.cyp
PI = 3.14159
count = 0
def area(r: float) -> float:
    global count
    count += 1
    return PI * r * r
```
```python
import geometry
from geometry import area as circle
def main(): print(f"{circle(2):.2f}", geometry.count, geometry.PI, __name__)
```
```text
12.57 1 3.14159 __main__
```

## 13. Built-ins

`print(*xs, sep=" ", end="\n", file=, flush=)`, `eprint` (the same to standard error), `input(prompt="")` (`EOFError` at the end), `len`,
`range`, `enumerate(x, start=0)`, `zip`, `map(f, x[, y])`, `filter(f, x)`, `reversed`, `sorted(x, key=, reverse=)`, `sum(x, start)`, `min`, `max` (with `key=`,
`default=`), `any`, `all`, `abs`, `round(x[, n])`, `divmod`, `pow(a, b[, mod])`, `ord`, `chr`, `hex`, `bin`, `oct`, `repr`, `ascii`, `str`, `int(x[, base])`, `float`, `bool`,
`list`, `dict`, `set`, `tuple`, `bytes(n)`, `isinstance(x, T)`, `issubclass(A, B)`, `type(x)` (the name of the type, a `str`), `hash`, `id`, `iter`, `next(it[, default])`,
`bytearray`, `frozenset`, `callable(x)`, `vars(x)`,
`getattr(x, "name"[, default])`, `hasattr`, `setattr`, `delattr` (the name must be known while compiling), `format`, `open(path, mode="r", encoding=, errors=, newline=)`, `exit(code=0)`, `quit`, `Channel`, `static_error("text")`.

In a `for` loop, a comprehension or as an argument of `sum`, `any`, `list`... `range map filter zip enumerate reversed` are lazy and need no memory. As a value
(`it = map(f, xs)`) `map filter zip enumerate reversed` are iterators: they run when an element is asked for, and once; where a `list[T]` is expected they give one.
`range`, `keys`, `values` and `items` give lists there. `print(*xs)` and `zip(*rows)` accept `*`; `zip` of a list of tuples gives the tuple of the columns.
`sum` of floats corrects rounding errors as CPython 3.12 does.
`int` has `bit_length bit_count`, `float` has `is_integer`.

**str**: `upper lower casefold swapcase title capitalize strip lstrip rstrip split rsplit splitlines partition rpartition join replace find rfind index rindex count startswith
endswith isdigit isnumeric isdecimal isalpha isalnum isspace isupper islower istitle isascii isidentifier isprintable ljust rjust center zfill encode removeprefix removesuffix expandtabs format`, `in`, `+`, `*`, `[i]`,
`[a:b:c]`. The search methods take `start, end`. `"%s: %5.1f" % (name, x)` and `"{}: {:5.1f}".format(name, x)` work as in Python; with a format that is a literal they are checked while compiling.
**list**: `append extend insert pop remove clear index count sort reverse copy reserve(n)`, `+ * in == <`, slices, `del xs[i]`, `[0] * n`, `[*xs, 1]`. `list[u8].decode()`.
**dict**: `get(k)` -> `V?`, `get(k, default)`, `keys values items pop popitem setdefault update clear copy`, `dict.fromkeys(xs, v)`, `dict(pairs)`, `dict(a=1)`, `a | b`,
`in`, `del d[k]`, `{**d, "k": v}`. Adding keys to a dict while looping over it raises `RuntimeError`.
**set**: `add remove discard pop clear copy update union intersection difference symmetric_difference difference_update intersection_update symmetric_difference_update issubset issuperset isdisjoint`, `| & - ^ in <= < >= >`.
**File**: `read(n) readline readlines write writelines close flush read_bytes(n) write_bytes`, iteration over lines, modes `r w a x` with `b` and `+`. Text is UTF-8. `open` returns a `File`, with `"b"` in the mode a
`BinaryFile`, and for another `encoding` an `EncodedFile`.
`newline=` is Python's: without it `\r`, `\n` and `\r\n` all end a line and are read as `\n`, and `\n` is written as the system has it (`\r\n` on Windows); `""` changes nothing, but all three end a
line; with `"\n"`, `"\r"` or `"\r\n"` only that ends a line, and `\n` is written as that. `tell()` counts bytes.
**Generators**: `next send throw close`; an `async def` gives a `Coroutine`.
**Task**: `join done`. **Channel**: `send recv try_recv close`, `len(ch)`.

Exceptions beyond those of section 9, with the same bases as in Python: `UnicodeError` (`UnicodeDecodeError UnicodeEncodeError`), and below `OSError`: `FileExistsError NotADirectoryError
IsADirectoryError PermissionError BlockingIOError InterruptedError TimeoutError ConnectionError` (`ConnectionRefusedError ConnectionResetError ConnectionAbortedError BrokenPipeError`).
`FrozenInstanceError` is raised by a frozen dataclass. `Warning` and its kinds `UserWarning DeprecationWarning PendingDeprecationWarning RuntimeWarning SyntaxWarning FutureWarning ImportWarning ResourceWarning` are for the module `warnings`.

```python
words = "to be or not to be".split()
d: dict[str, int] = {}
for w in words: d[w] = d.get(w, 0) + 1
print(sorted(d.items(), key=lambda p: (-p[1], p[0]))[:2], max(d, key=d.get), "-".join(reversed("abc")))
a, b = zip(*[(1, "x"), (2, "y")])
print(a, b, *a, sep="|")
print("abcabc".find("c", 3), "a=b=c".partition("="), [1, 2, 3, 4][::-2], {1} <= {1, 2}, type(d), sum([0.1] * 10))
```
```text
[('be', 2), ('to', 2)] to c-b-a
(1, 2)|('x', 'y')|1|2
5 ('a', '=', 'b=c') [4, 2] True dict[str, int] 1.0
```

Format specs follow Python: `[[fill]align][sign][#][0][width][,_][.prec][type]` with types `d b o x X c e E f F g G % s`, plus `!r`, `!s` and `{x=}`.
A class formats itself with `__format__(self, spec: str) -> str`, which is called when there is a spec.

```python
x = 1234567.891
print(f"{x:,.2f} {42:05d} {255:#x} {'a':*^5} {0.256:.1%} {x=:.0f} {'q'!r:>5}")
```
```text
1,234,567.89 00042 0xff **a** 25.6% x=1234568   'q'
```

## 14. FFI

```python
extern "math.h" def cbrt(x: float) -> float   # include the header
extern "string.h" def strlen(s: cstr) -> int
extern def getpid() -> i32                    # without a header, the prototype is generated
print(cbrt(27.0), strlen("abc"), getpid() > 0)
```
```text
3.0 3 True
```
`extern "sqlite3.h" link "sqlite3" def sqlite3_libversion() -> cstr` also links a library.

Two words at the end of a declaration tell what happens when threads are at work:

```python
extern "stdlib.h" def llabs(x: int) -> int threadsafe
extern "string.h" def memset(to: ptr, value: i32, n: int) -> ptr threadsafe changes to

def cleared(n: int) -> int:
    row = [7] * n
    memset(row, i32(0), 8 * n)
    return sum(row) + llabs(-n)
print(parallel [cleared(i) for i in range(4)])
```
```text
[0, 1, 2, 3]
```
`at_exit`: the functions that it is given are called when the main program has ended, and not before. `threadsafe`: several threads may call the function at the same time, because it keeps no state that they share, or guards it. `changes a, b` names the parameters that it changes: lists,
also as an address, dictionaries, objects, files, and all that these lead to. What other threads can see must not be given to these. A function without `threadsafe` is refused in `parallel for`, `parallel [...]` and spawned code. The functions of `math.h`
that get and return numbers need no word, except `lgamma` and its old name `gamma`, which write the sign into a variable of the process; `modf` and others that write through an address need
it, and so does everything in a file `math.h` of your own. The compiler believes what the words say.
A header is looked for next to the module that names it, then next to the entry file, then where the C compiler looks. A library may lie next to the entry file, too.
`int`=`int64_t`, `float`=`double`, `str` passes as `const char*` when the parameter is declared `cstr`; `str(p)` copies a `cstr` result (`""` for a null pointer).

## 15. Tests and tool

`test "name":` blocks run under `cypra test file.cyp`, after the top-level code of the file and without calling `main`; `cypra run` skips them. The status is 1 when one fails.

```python test
def double(x): return x * 2
test "doubling":
    assert double(21) == 42
```
```text
  ok    doubling
1 passed, 0 failed
```

| Command | |
|---|---|
| `cypra run file.cyp [args]` | compile, with a cache, and run; `cypra file.cyp` for short; `-` reads the program from standard input |
| `cypra build file.cyp [-o out]` | standalone executable |
| `cypra check file.cyp` | errors only |
| `cypra test file.cyp` | run the `test` blocks |
| `cypra fmt [--check] path...` | format files, and the `.cyp` files in folders |
| `cypra repl` | interactive session; `:help` lists its commands |
| `cypra lsp` | language server for editors |
| `cypra new name` | folder with a first program |
| `cypra version` | |
| `cypra info` | what Cypra has recognised of this computer: the processor, and the graphics card with its speed |
| `cypra prepare` | compile the runtime now, so that the first program does not have to wait for it: for whoever installs Cypra, for example in an image of a container |

The C code of a big program is compiled in several files at the same time, and the cache keeps each of them: after a change only the files with changed functions
are compiled again.

Options of `run`, `build` and `test`: `--debug` (no optimisation, call stacks), `--native` (every instruction of this CPU), `--fast` (optimise less, compile sooner),
`--cores` (ordinary loops use all cores where the result stays the same, see section 11), `--explain` (the same, and says why a loop does not), `--emit-c`, `-v`. Environment: `CYPRA_CC` (the C compiler: GCC or Clang from version 16 on, for example `CYPRA_CC=clang`; default: `gcc`, then `cc`, then `clang`), `CYPRA_CACHE` (default `~/.cypra/cache`), `CYPRA_STD` (folder with
another copy of the standard library), `CYPRA_AHEAD=off` (loops do not ask the memory early for what their next rounds need), `NO_COLOR`; for programs `CYPRA_NOTES=off` (no note when a parallel loop runs in order, see section 11, nor when a handler of a web server changes data that only its own connection sees), `CYPRA_THREADS` (most threads of a parallel loop, a loop shared by `--cores` or a big matrix product; default: one for each logical
processor) and `CYPRA_CPU` (`basic`, `v2` or `v3`: do without the instructions of newer processors, for tests; `v2+clmul`, `v3+sha+clmul`: but with the named special ones).

A program made by `cypra build` runs on every processor of its kind and uses what the one it runs on can do: functions with loops over numbers that gain from AVX2 are
in the file twice, and the program chooses when it starts. Functions that use a special instruction through the module `bits` (SHA, products without carries) have one more version. There is nothing to write or to select for that, and the results are the same to the last bit. `cypra run`
compiles these functions for the processor of this machine only. With `--native` the whole program is compiled for it and may not run elsewhere; that is rarely faster.

## 16. Differences from Python

* `int` has 64 bits and overflow raises `OverflowError`; `bigint.BigInt` has no limit.
* One type per variable, list, dict and function result: a variable that gets both 3 and 0.5 is a `float`, so it prints `3.0`. No `eval`, monkey-patching, metaclasses or multiple inheritance.
* This holds for `**kw` as well: `f(size=15, line=1.6)` puts `15.0` into it.
* A value whose type the program wrote as `T?` has to be checked for `None` before use. Where the type was only found out, it is as in Python (section 8).
* `map`, `zip`, `keys`... are lists when stored; `{}` prints the elements in insertion order for sets as well; `[1, 2.5]` is `[1.0, 2.5]`.
* `type(x)` is a text (not in a `.py` file, see section 12); `repr(ValueError(""))` is `ValueError()`; `hash` gives other numbers.
* Default arguments are evaluated anew at each call.
* `x.items += f()`, where `f` itself puts another list into `x.items`: the list of `f` stays there. Python puts the old one back, with the new elements.
* Lists, tuples and dictionaries compare their elements with `==` only. Python takes the same object for equal without asking, which shows with `nan` and with an `__eq__` that says no to its own object:
  `[nan] == [nan]` and `nan in [nan]` are `False`.
* When functions of the program run inside of one operation and look at what it is working on, they may see something else than in Python: `xs.extend(...)` and `xs += ...` with a generator take all of
  its values first, `min`, `max` and `sum` of a list comprehension do without the list, `xs.sort()` leaves the list as it is until the new order is known, and a set that a `__repr__` makes larger is
  shown with the new elements.
* A generator that is thrown away half way runs its `finally` at the place where Python does it, but see section 5 for one that an object, a list or a closure holds. When an exception leaves a function,
  the generators in its variables are closed before the handler runs, in Python after it; when a program ends with an exception or `sys.exit()`, those in variables of the module are not closed.
* Where only the running program knows which subclass an object has, a special method or attribute whose types do not fit those of the other classes raises `TypeError` when it is reached; Python would go on.
* A mutable value with a type in a class body (`items: list[int] = []`) is made anew for every object in a `.cyp` file; in a `.py` file the class has it and all objects share it, as in Python.
* `b += b` for a `bytearray` appends its bytes once more; CPython raises `BufferError` there.
* A list or dict display with values of different types is a `json.Value`: it holds copies of the lists and dicts that are put into it, a tuple in it becomes a list, and keys that are numbers become texts. `zip(*rows)` of tuples with values of different types gives such copies, too.
* `a and b` and `a or b` of a `bool` and a value of another type give a `bool` when the result is stored; `print()`, `str()` and f-strings show the side that decides, as in Python.
* `f(**kwargs)` passes on what the function has changed in `kwargs`; a name that only the running program knows raises `TypeError`.
* `deepcopy()` gives every `__deepcopy__` an empty `memo` and may call these methods in another order than Python.
* How often `sorted`, `sort`, `min` and `max` ask an `__lt__` of the program, and in which order, is not fixed; it differs between versions of Python, too.
* `is` between two texts says whether they lie in the same place. The language may copy a text, so use `==`.
* The standard library has the same names but its own rules: see [LIBRARY.md](LIBRARY.md) or the comment at the top of each file in `std/`.
