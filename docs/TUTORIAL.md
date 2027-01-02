# Learn Cypra

Cypra is a language that is written like Python and becomes a native program, by way of C. Its files end in `.cyp`.

You can copy and run every example here, and the text below it is what it really prints. You need no knowledge of Python, but if you know it,
begin with [section 15: From Python to Cypra](#15-from-python-to-cypra).

Contents: [1 A first program](#1-a-first-program) · [2 The basics](#2-the-basics) · [3 Types](#3-types-are-inferred) · [4 No surprise None](#4-no-surprise-none-errors) ·
[5 Classes](#5-classes) · [6 enum and match](#6-enum-and-match) · [7 Errors and files](#7-errors-and-files) · [8 Functions are values](#8-functions-are-values-and-generators) ·
[9 The library](#9-the-standard-library) · [10 Several files](#10-a-program-of-several-files) · [11 All cores](#11-all-cores-of-the-processor-safely) · [12 Tests](#12-tests-are-part-of-the-language) ·
[13 Tools](#13-tools) · [14 C libraries](#14-calling-c-libraries) · [15 From Python](#15-from-python-to-cypra)

## 1. A first program

After [installing Cypra](../README.md#install), put this in a file called `hello.cyp`:

```python input=Sara
name = input("What is your name? ")
print(f"Hello {name}!")
```
```text
What is your name? Hello Sara!
```

Then, on the command line:

```
cypra run hello.cyp        compile and run (the second time it starts at once)
cypra build hello.cyp      makes a standalone hello.exe that you can give to anyone
cypra check hello.cyp      only look for errors
```

The letter `f` before a string means: put the value of what is between `{}` in its place.

## 2. The basics

A variable is created by its first assignment. A block begins with a colon `:` and is marked by indentation (4 spaces). There are no braces `{}` and no semicolons.

```python
price = 20
count = 3
total = price * count           # this is a comment
if total > 50:
    print("a lot:", total)
elif total == 50:
    print("fifty")
else:
    print("a little")

for i in range(3):              # 0, then 1, then 2
    print(i, end=" ")
n = 10
while n > 0:
    n -= 4
print(n, 7 / 2, 7 // 2, 7 % 2, 2 ** 10)
```
```text
a lot: 60
0 1 2 -2 3.5 3 1 1024
```

`/` is division with a fraction, `//` integer division, `%` the remainder, and `**` the power.

**Strings, lists and dictionaries:**

```python
names = ["Ali", "Sara", "Zainab"]
names.append("Omar")
print(names[0], names[-1], names[1:3], len(names))
for i, name in enumerate(names):
    if "i" in name: print(i, name)

ages = {"Ali": 30, "Sara": 25}
ages["Omar"] = 41
for name, age in ages.items():
    print(f"{name}: {age}")
print("Ali" in ages, sum(ages.values()))

words = "fast and simple".split()
print(len(words), "-".join(words), [len(w) for w in words])
print({x % 3 for x in range(10)}, [x * x for x in range(6) if x % 2 == 0])
```
```text
Ali Omar ['Sara', 'Zainab'] 4
0 Ali
2 Zainab
Ali: 30
Sara: 25
Omar: 41
True 96
3 fast-and-simple [4, 3, 6]
{0, 1, 2} [0, 4, 16]
```

The line `[x * x for x in range(6) if x % 2 == 0]` builds a whole list in one line: the square of every even x.

**Functions** are defined with `def` and return their result with `return`. A parameter with a default value can be left out, and a parameter can be given by its name:

```python
def power(base, exp=2):
    result = 1
    for _ in range(exp):
        result *= base
    return result

print(power(5), power(2, 10), power(exp=3, base=3))
```
```text
25 1024 27
```

> Try it: write a function that returns the greatest number of a list without using `max`.

## 3. Types are inferred

You do not have to write types, but the language knows all of them before the program runs:

```python
def area(w, h=1):
    return w * h

print(area(3, 4))       # a version for integers
print(area(2.5, 4))     # a version for floats
```
```text
12
10.0
```

With the following line added, the program would not start at all. The error appears before the program runs, with its place and its reason:

```python error more
print(area("a", "b"))
```
```text
error: unsupported operand types for '*': str and str
note: while checking area(str, str) for this call
```

You write a type when you want to document something or when the language asks for it, for example when you begin with an empty list and nobody can know what will go into it:

```python
scores: dict[str, int] = {}
def add(name: str, points: int) -> int:         # -> int means that the result is an integer
    scores[name] = scores.get(name, 0) + points
    return scores[name]
add("Ali", 3)
print(add("Ali", 4), type(scores), type(2.5), type("a"))
```
```text
7 dict[str, int] float str
```

| Type | Example |
|---|---|
| `int`, `float`, `bool`, `str` | `5`, `2.5`, `True`, `"text"` |
| `list[int]`, `dict[str, int]`, `set[str]` | `[1, 2]`, `{"a": 1}`, `{"a", "b"}` |
| `(int, str)` | a tuple, which does not change: `(1, "a")` |
| `int?` | a number or `None` |
| `fn(int) -> str` | a function |

All elements of a list have one type. A variable has one type too, but you can begin a new variable with the same name: `x = input()` and then `x = int(x)`.

## 4. No surprise None errors

`None` means "there is no value". A value of type `T?` cannot be used before it has been checked:

```python
def find(names: list[str], who: str) -> int?:   # int? means: a number or None
    for i, n in enumerate(names):
        if n == who: return i
    return None

i = find(["Ali", "Sara"], "Sara")
if i is not None:
    print(i + 1)             # correct: inside the condition it is an int
print((i ?? 0) + 1)          # another value in case it is None
```
```text
2
2
```
```python error
def age(name: str) -> int?: return 30 if name == "Ali" else None
print(age("Sara") + 1)           # the result may be None
```
```text
error: unsupported operand types for '+': int? and int
hint: one side may be None: check it first, or use 'x!'
```

This holds wherever the program says `T?`. Where it does not, as in `ages.get("Sara") + 1`, the mistake shows when the line runs: a `TypeError`, as in Python.

`x?.field` gives `None` if x is `None`, and `x!` means: I am sure, and if I am wrong, raise `NoneError`.

## 5. Classes

A class combines data with the functions that work on it:

```python
class Animal:
    name: str
    legs: int = 4
    def speak(self) -> str: return "..."
    def rename(self, name: str): self.name = name

class Dog(Animal):                      # a Dog is an Animal, and it changes speak
    def speak(self): return f"{self.name}: woof"

rex = Dog("Rex")
print(rex)
rex.rename("Max")
zoo = [rex, Animal("Goldfish", legs=0)]
for a in zoo: print(a.speak(), a.legs)
```
```text
Dog(name='Rex', legs=4)
Max: woof 4
... 0
```

The fields that you write give you a constructor and printing for free. You write `__init__` only when you need logic of your own, and its parameters need types:

```python
class Account:
    def __init__(self, owner: str, balance: int = 0):
        if balance < 0: raise ValueError("negative balance")
        self.owner = owner
        self.balance = balance
    @property
    def rich(self) -> bool: return self.balance > 1000
a = Account("Sara", 5000)
a.balance += 100
print(a, a.rich)
```
```text
Account(owner='Sara', balance=5100) True
```

A **struct** is like a class, but it is a value: it is copied, and stored directly inside lists. This is what makes calculations fast. `__add__` defines the meaning of `+`:

```python
struct Vec2:
    x: float
    y: float
    def __add__(self, o: Vec2) -> Vec2: return Vec2(self.x + o.x, self.y + o.y)
a = Vec2(1, 2)
b = a               # a copy, not another name for the same thing
b.x = 10
print(a, b, a + b)
```
```text
Vec2(x=1.0, y=2.0) Vec2(x=10.0, y=2.0) Vec2(x=11.0, y=4.0)
```

A **trait** describes what a class must be able to do. If you forget a required method, the compiler tells you:

```python
trait Shape:
    def area(self) -> float
class Square(Shape):
    side: float
    def area(self): return self.side ** 2
class Circle(Shape):
    r: float
    def area(self): return 3.14 * self.r ** 2
shapes: list[Shape] = [Square(2), Circle(1)]
print([s.area() for s in shapes])
```
```text
[4.0, 3.14]
```

## 6. enum and match

An `enum` is a type with several forms, and every form can carry data. `match` chooses by the form:

```python
enum Result[T]:
    Ok(value: T)
    Err(reason: str)

def divide(a: float, b: float) -> Result[float]:
    if b == 0: return Result.Err("division by zero")
    return Result.Ok(a / b)

for r in [divide(1, 0), divide(1, 4)]:
    match r:
        case Ok(v): print(v)
        case Err(why): print("error:", why)

def describe(n: int) -> str:
    match n:
        case 0: return "zero"
        case 1 | 2 | 3: return "few"
        case x if x < 0: return "negative"
        case _: return "many"
print(describe(2), describe(-5), describe(100))
```
```text
error: division by zero
0.25
few negative many
```

If you forget one of the forms of an `enum`, the compiler rejects the program and names the missing one.

## 7. Errors and files

```python input=five
try:
    n = int(input())
    print(n * 2)
except ValueError as e:
    print("this is not a number:", e)
finally:
    print("finished")
```
```text
this is not a number: invalid literal for int() with base 10: 'five'
finished
```

You raise an error yourself with `raise ValueError("the reason")`, and you make a new kind with `class MyError(Exception): pass`. An error that nobody catches ends the program and prints its place.

`with` closes the file by itself, whatever happens:

```python
with open("notes.txt", "w") as f:               # "w" write, "a" append, "r" read
    f.write("The first line\n")
    f.write("The second line\n")
with open("notes.txt") as f:
    for line in f: print(line.strip(), len(line))
try: open("missing.txt")
except FileNotFoundError as e: print(e)
```
```text
The first line 15
The second line 16
[Errno 2] No such file or directory: 'missing.txt'
```

Integers have 64 bits, and going beyond the limit raises `OverflowError` instead of silently giving a wrong result. Do you want them to wrap around? Use `+%` and `*%`.
For huge numbers: `from bigint import big`.

## 8. Functions are values, and generators

A function is a value like any other: you put it in a variable and pass it to another function. A `lambda` is a small function without a name:

```python
people = [("Ali", 30), ("Sara", 25), ("Omar", 41)]
people.sort(key=lambda p: p[1])
print(people)
print(max(people, key=lambda p: len(p[0])), list(map(lambda p: p[1] + 1, people)))

def counter():
    n = 0
    def tick():
        nonlocal n              # we change the n of the outer function
        n += 1
        return n
    return tick
c = counter()
c()
print(c())
```
```text
[('Sara', 25), ('Ali', 30), ('Omar', 41)]
('Sara', 25) [26, 31, 42]
2
```

A generator is a function with `yield` in it: it gives its values one after the other when they are asked for, so it does not need memory for all of them:

```python
def fibonacci():
    a, b = 0, 1
    while True:
        yield a
        a, b = b, a + b

for x in fibonacci():
    if x > 50: break
    print(x, end=" ")
print()
print(sum(x * x for x in range(1000)), any(x > 7 for x in [3, 9]))
```
```text
0 1 1 2 3 5 8 13 21 34 
332833500 True
```

## 9. The standard library

Cypra comes with a library for most everyday work, with the same names as in Python. This program reads data and summarises it:

```python
import json
from collections import Counter
from datetime import date
from statistics import mean

data = json.loads('[{"name": "Ali", "city": "Basra", "born": "1995-03-20"}, {"name": "Sara", "city": "Najaf", "born": "2001-11-02"}, {"name": "Omar", "city": "Basra", "born": "1988-07-15"}]')
cities = Counter([p["city"].as_str() for p in data])
print(cities.most_common(1))
born = [date.fromisoformat(p["born"].as_str()) for p in data]
print(min(born), (max(born) - min(born)).days, mean([d.year for d in born]))
```
```text
[('Basra', 2)]
1988-07-15 4858 1994.6666666666667
```

`p["city"]` is of type `json.Value` here, because JSON can contain anything. That is why we take the string out of it with `as_str()`.

A second example: regular expressions, random numbers, measuring time, and keeping earlier results in a dictionary:

```python
import random
import re
import time

print(re.findall(r"\d+", "room 12, floor 3"), re.sub(r"\s+", " ", "too    many spaces"))
rng = random.Random(42)             # the same seed gives the same numbers
dice = [rng.randint(1, 6) for _ in range(1000)]
print(1 <= min(dice) and max(dice) <= 6)

memo: dict[int, int] = {}
def fib(n: int) -> int:
    if n < 2: return n
    if n not in memo: memo[n] = fib(n - 1) + fib(n - 2)
    return memo[n]
start = time.perf_counter()
print(fib(80), time.perf_counter() - start < 1)
```
```text
['12', '3'] too many spaces
True
23416728348467685 True
```

| You want to... | Use |
|---|---|
| calculate | `math` · `statistics` · `random` · `bigint` · `fractions` |
| sort, count and go through elements | `collections` · `itertools` · `heapq` · `bisect` · `functools` |
| work with text | `re` · `string` · `textwrap` |
| read and write data | `json` · `csv` · `base64` · `hashlib` |
| work with time | `datetime` · `time` |
| work with files and the system | `os` · `os.path` · `glob` · `shutil` · `tempfile` · `subprocess` · `sys` |
| make a command line tool | `argparse` · `logging` |
| use the network | `http` · `net` |

Every module and every function is explained, with examples, in the [reference of the library](LIBRARY.md).

## 10. A program of several files

Every `.cyp` file is a module that can be imported. Put this in `shapes.cyp`:

```python file=shapes.cyp
PI = 3.14159
def circle(r: float) -> float: return PI * r * r
def _helper(): pass             # a name that begins with _ is private to this file
```

And this in a file next to it:

```python
import shapes
from shapes import circle

def main():
    print(f"{circle(2):.2f}", shapes.PI)
```
```text
12.57 3.14159
```

If the file that you run has a function called `main` without parameters, it is called automatically.

## 11. All cores of the processor, safely

```python
squares = [0] * 1000
total = 0
parallel for i in range(1000):      # the steps are spread over all cores
    squares[i] = i * i
    total += i
print(total, squares[999])

def slow(x: int) -> str: return f"<{x}>"
print(parallel [slow(x) for x in range(4)])     # a list of results, in order
```
```text
499500 998001
['<0>', '<1>', '<2>', '<3>']
```

If the code would let two threads change the same thing, the compiler rejects it:

```python error
items: list[int] = []
parallel for i in range(10): items.append(i)
```
```text
error: data race: 'append' changes a list that other threads can see inside a parallel loop
hint: write results to 'out[i]' at the loop index, accumulate numbers with '+=', or build new objects inside the loop
```

An independent task in another thread, which communicates through a `Channel`:

```python
def work(ch: Channel[int]) -> str:
    for i in range(3): ch.send(i)
    ch.close()
    return "done"

ch = Channel[int](10)
t = spawn work(ch)
for v in ch: print(v)
print(t.join())                     # waits for the task and takes its result
```
```text
0
1
2
done
```

The task gets a copy of its arguments, so it cannot spoil the data of others. Do not forget `join`: when the main program ends, tasks that have not finished are stopped.

## 12. Tests are part of the language

```python test
def double(x): return x * 2

test "doubling":
    assert double(21) == 42
    assert double("ab") == "abab"
```
```text
  ok    doubling
1 passed, 0 failed
```

`cypra test file.cyp` runs them, and shows both values when one fails: `AssertionError: double(2) == 5  (left: 4, right: 5)`. `cypra run` ignores them.

## 13. Tools

**A new project:** `cypra new game` makes a folder with a `main.cyp` that contains a function and a test.

**Formatting:** `cypra fmt file.cyp` puts spaces and indentation in one uniform style, and also accepts a whole folder. `cypra fmt --check .` tells you what needs formatting without changing it.

**Quick experiments:** `cypra repl` is an interactive session; write a line and see its value. A block ends with an empty line:

```
>>> x = 5
>>> x + 1
6
>>> def double(n): return n * 2
...
>>> double(x)
10
>>> :type double(2.5)
float
>>> :help
```

With every new line the session runs everything before it again (and shows only what is new), so do not use it for writing files or for slow work. `:undo` removes the last line, and `:save FILE` saves what you have written.

**When a program stops with an error,** Cypra shows the line and the reason. To find out how it got there, add `--debug`:

```
$ cypra run --debug shop.cyp
Traceback (most recent call last):
  in <main> (shop.cyp:2)
  in average (shop.cyp:1)
shop.cyp:1:43:
    def average(xs: list[int]) -> int: return sum(xs) // len(xs)
                                              ^
ZeroDivisionError: division by zero
```

A program with `--debug` is slower, so do not measure speed with it. `cypra run --native` uses everything that your processor can do; the result may not work on another computer.

**VS Code:** The folder `tools/vscode` has an extension that colours the code, shows errors while you type and the type of a name under the pointer, completes names, formats the file, and adds buttons for running
and testing. To install it, copy the folder to `~/.vscode/extensions/cypra-0.2.0` (on Windows: `%USERPROFILE%\.vscode\extensions\cypra-0.2.0`) and restart the editor. `cypra` has to be in the
`PATH`, or you write its full path in the setting `cypra.path`. The setting `cypra.inlayHints` shows the inferred types inside the code, which is very useful for learning.
Other editors that support LSP can run `cypra lsp`.

| Command | What it does |
|---|---|
| `cypra run file.cyp [args]` | run; what follows the name of the file reaches the program in `sys.argv` |
| `cypra build file.cyp -o app.exe` | a standalone executable |
| `cypra check file.cyp` | only the errors; this is the fastest |
| `cypra test file.cyp` | the tests |
| `cypra fmt path` | formatting |
| `cypra repl` | an interactive session |
| `cypra new name` | a new project |

## 14. Calling C libraries

```python
extern "math.h" def cbrt(x: float) -> float
print(cbrt(27.0))
```
```text
3.0
```

This is the only door out of the safety guarantees, because Cypra does not check C code. So a C function is refused in parallel code until you vouch for it. Write `threadsafe` behind the
declaration when several threads may call it at the same time, and `threadsafe changes a` when it also writes into the list `a`:

```python
extern "stdlib.h" def llabs(x: int) -> int threadsafe
print(parallel [llabs(-i) for i in range(5)])
```
```text
[0, 1, 2, 3, 4]
```

## 15. From Python to Cypra

Most of what you know works as it is. These are the differences that surprise people most:

| Python | Cypra |
|---|---|
| a variable holds any type | one type for every variable (but you can begin a new variable with the same name) |
| `int` without a limit | 64 bits, and overflow raises `OverflowError`; `BigInt` when you need it |
| a list or a dictionary with mixed types | works, and every value in it is of type `json.Value`; but `[1, 2.5]` becomes `[1.0, 2.5]` |
| `d.get(k) + 1` may fail at run time | the same, but a compile error where the type was written as `T?`; use `d.get(k, 0)`, `??` or `if` |
| using a variable that has no value yet is an error at run time | a compile error, except for a variable that is assigned in a loop: that one is checked at run time |
| `def f(x, acc=[])` is one shared list | a new list in every call |
| `map`, `zip` and `d.keys()` are special objects | lists if you store them, lazy inside `for`, `sum` and the like |
| `(x * k for x in xs)` sees later changes of `k` | takes a copy of the variables when it is created |
| `print(type(x))` prints `<class 'int'>` | `type(x)` is a string: it prints `int` |
| `RecursionError` can be caught | ends the program |
| threads are guarded by the GIL and do not speed up calculations | `parallel for` on all cores, and a data race is a compile error |

What you gain: speed, one executable file, many errors that are found before the program runs, `struct`, `enum` and an exhaustive `match`, and all cores of the processor.

The complete specification is in [SPEC.md](SPEC.md), the reference of the library in [LIBRARY.md](LIBRARY.md), and finished programs are in the folder `examples`.
