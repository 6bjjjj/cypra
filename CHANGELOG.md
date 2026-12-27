# Changes

## 0.2.2, 27 December 2026

**Please update when you use `spawn`.** 0.1.x, 0.2.0 and 0.2.1 accept programs with a data race in these cases; they are compile errors now, each with a test:

- A task reads the global variable `H` while the program changes the same object through another name. Only `H = G` was seen. Now the compiler follows each object through the whole program: `H = [row for row in G]`, `A, B = G`, a constructor or a method of a struct that keeps the object, functions, closures, exceptions and generators that hand it on, and `G.append(H[0])`.
- The `__str__`, `__eq__` or `__hash__` of an object that a task shows or compares reads a global variable, or a function value that the task calls does, and the variable gets its value only when the task is running already.
- A closure or a generator that was made before the task started changes a list of the table that the task reads.
- Two closures share a variable (`nonlocal n; n += 1`): the task calls one of them, for example a decorated function, while the program calls the other one.

Fewer correct programs are refused, too:

- A change counts only while a task may be running that knows the variable. A module may set up a struct through its methods before the first task exists; 0.2.0 and 0.2.1 refused tasks that read it.
- Tables that share their elements with other lists, such as `sorted(TABLE)`, `zip(A, B)` or `max(A)`, stay readable for tasks as long as nobody changes the elements.

Some correct programs are still refused, for example when an object keeps a list of the table in one field and changes a list in another field while a task reads the table. Passing the table to the task as an argument always works.

Other bug fixes

- `box[0].move(1)`, where `__getitem__`, a property or a method hands out a struct and `move()` changes a part of it (`self.place.shift(1)`, `self.pair[-1].x = 1`, `if self.maybe is not None: self.maybe.x = 1`, `Place.move(self, 1)`, `setattr(self, "x", 1)`): the change went to a copy.

## 0.2.1, 27 December 2026

- 0.2.0 refused correct programs that use a compiled pattern of `re`, a `Decimal` or a `BigInt` in a `parallel for`, `parallel [...]` or `spawn`: "data race: 'findall' changes an object that other threads can see". Its new list of the C functions of the library named three as changing a list that they only read.

## 0.2.0, 27 December 2026

**Please update.** 0.1.0, 0.1.1 and 0.1.2 can give wrong results without an error message in these cases, each with a test now:

- A loop that stores into a list and reads the same list under another name. `for i in range(n): s = 0.0; for k in range(n): s += a[i][k] * x[k]; y[i] = s` was wrong when `y` is itself a row of `a`, and so was a loop that calls a function which reads the whole list (`total(xs)`, `v in xs`, `xs.count(v)`, `xs < ys`), because several rounds ran at the same time.
- `pairs[i][0].name = f"..."`, a store into a struct inside of a tuple, in a loop that makes many texts: the memory of the new text could be used again while the struct still had it.
- Data races that the compiler accepted. In a `parallel for`: a change of a struct inside of a tuple, of the objects that are the keys of a dictionary made in the loop, or of an object that `g.throw()` gives back; `throw()` and `close()` of a shared generator; `del` of a field or of a global variable; a `__hash__`, `__eq__` or `__str__` that changes its object; `bits.set_u64()` and the like on a shared `bytearray`; `spawn make(shared)()` with a `make` that changes `shared`; and `out[i] += 1` in a loop from a negative number beyond 0. With `spawn`: a task that reads a global struct, or a list of structs, which a method changes meanwhile. They are compile errors now, and the last loop runs in order. `out[i].move(other[k])` raises `RuntimeError` when `out` and `other` are the same list.
- `--cores` with a loop that changes a struct through a method, when the struct is a global variable, belongs to the function around a closure, lies in a tuple or may have no value yet: the rounds ran at the same time.
- `del` of a global variable inside of a function: a second `del`, or reading the variable afterwards, raised no `NameError`.
- A struct inside of a tuple that a closure changes or reads, and a struct that a generator expression reads: each had a copy instead of the variable. `d.get(k)!.move(1)` on a struct in a dictionary changed a copy, too; that is a compile error now, as for functions that return a struct.
- `parallel for` that writes a list which a function it calls reads as a global variable: the result changed from run to run. Such a loop now runs its iterations in order.
- `rows[i][k] = v` in a loop that also appends to that row under another name: the value could be lost.
- `for ... else` around a matrix product, a transposed copy or a sum of products, and `break` in the `else` of a loop over a row of a constant table: the `else` block did not run, or did not leave the loop around it.
- `at(self.a, self.turn())` where `turn()` gives `self.a` another list: the small function saw the new list instead of the old one.
- A variable of a module in a loop that converts numbers, such as `int(x)` of a float: in rare cases another value was read.
- A long loop that adds up remainders and sets a temporary variable twice: `q = j % 5; t = q; q = j % 7; s += t` added `j % 7`.
- `2.5 in range(5)` was `True`: a float is in a range only when it is a whole number.
- A text with the word `BG_WIDE_VECTORS`, a name inside of the generated code, was changed.

New

- One analysis decides whether the rounds of a loop are independent of one another, and every optimization that reorders rounds asks it: which lists a round reads and stores into, under any name, and how far apart the places are. When it cannot prove it, the loop stays as it is written. More loops run with vectors than before, such as those that read the row above, an element further on, or another column of a flat matrix.
- Loops over bits, such as checksums, are recognized by what they calculate and not by how they are written: the compiler works out how each bit of the new value depends on the old one and the input.
- Clang 16 or later can compile the generated code on Linux: it is used when there is no GCC, or with `CYPRA_CC=clang`.
- `**kw` with objects among the arguments.
- `tests/run.py --part 2/3` runs a part of the suite; `tests/tools/gate.py` runs every test that makes random programs.

Other bug fixes

- `http.Server` goes on when the system gives it no further thread: only that client is turned away. A server of `asyncio.start_server()` goes on after a failed `accept()`, for example when no more files can be opened.
- `up = list(range(n))` with a small `n` that the compiler knows stopped it with an internal error.
- `xs[drain(xs)]`, `xs + [xs.pop()]`, `xs[:grow(xs)]`, `f(xs, drain(xs))`: an operand that is a list is only a reference, so what a later operand does to the list counts. Before, elements behind the end could be read or written without an `IndexError`.
- `ks.count(k)` and `ks.remove(k)` with an `__eq__` that changes another list.
- `xs *= n` changes the list itself, which its other names see.
- Subclasses: a variable, list, dict or set of a base class uses the special methods of the object's own class (`__eq__`, `__lt__`, `__str__`, `__bool__`, `__hash__`, `__len__`, `__format__`, `__contains__`, `__iadd__` ...), and in operators an object of a subclass on the right side is asked first. Static and class methods, class attributes, properties, `hasattr`, `getattr` and `callable` follow the class of the object, too.
- Class attributes when objects, subclasses or other classes use the same name; `super().__init__()` of a base class without a constructor no longer resets fields.
- After `isinstance(self.x, C)` the program goes on with the object that is there now.
- `x == None` asks the `__eq__` of `x`; `isinstance(True, int)` is `True`; `isinstance(e, OSError)` also holds for exceptions of the runtime that the program does not name.
- Generators that are thrown away half way run their `finally` blocks and `with` statements at once, in recursion, in methods that subclasses override, in `zip()`, `next()` and pipelines, too. `g.throw()` and `g.close()` reach the generator behind `yield from`.
- `except E as e` deletes the name `e` afterwards.
- Order of evaluation: `p.new().x = p.count`, `xs[f():g()] = self.buf`, `x < (x := x + 1)`, `a, b = p, (a := q)`, `dict.get`, `pop` and `update`, `sum`, `min`, `max`, `sorted`, `next`, `print` with `sep=` and `end=`, and which of several arguments that fail raises first.
- `sorted()`, `list()` and `tuple()` of a list that something else holds always copy it.
- `next()`, `min()` and `max()` give back an element that is `None`.
- `combinations()`, `permutations()` and `product()` copy their inputs at the call.
- `Counter`: `+=`, `-=`, `|=` and `&=` change the counter that others hold too, and `get()` of a missing key is `None`.
- `**kwargs` that a function changes is passed on with the changes: `kwargs.pop("debug", None)` before `f(**kwargs)`.
- `%` formats with flags, `*`, precision, `%a` and `%%`; `rsplit()` with a separator that overlaps itself; `partition("")` raises `ValueError`.
- `copy.deepcopy()` calls the `__deepcopy__` of objects inside of others; `@total_ordering` and `@cached_property` as in Python; an exception in `__lt__` during `heappush()` or `heappop()` no longer loses an item.
- A value in a class body that comes from a call is calculated once, when the class is made.
- `iter()` of a dict or a set notices that elements came or went.
- `asdict()` and `json.dumps()` of an object of a class without fields.

## 0.1.2, 27 December 2026

Bug fixes: code of the program that runs in the middle of a statement and changes what the statement is working on.

- With GCC 14 or later, programs that build a dictionary from two lists of the same function, such as `d = dict(zip(names, items))` with objects or lists as values, were refused: "the C compiler rejected the generated code". They compile now.
- On Linux with GCC 14 or later, programs that import Python modules (`import python.sys`) were refused by the C compiler as well.
- `zip(xs, grow(xs))` and `enumerate(xs, start(xs))`: the loop sees what the later argument did to the list, and `zip(d, learn(d))` no longer raises `RuntimeError`.
- `for x, y in zip(obj.items, generator())`: when the generator gives `obj.items` another list or text, the loop goes on with the old one. It could read memory that was in use again.
- `for w in words: out.append(f(words, w))`: when `f` makes `words` shorter, `out[4]` raises `IndexError` where it has to.
- A method that runs before `super().__init__()` finds that the fields of the base class are missing.
- `xs[f(x := y)] = x` and `d[(n := 1)] = n` store the old value of the variable.
- `print(a, b)` works out all values first and then shows one after the other, also when a `__str__` prints something itself or raises.
- An object whose `__next__` returns `None` does not end the loop.

New test tool: `tests/tools/random_hooks.py` makes random programs with such code everywhere and compares them with CPython.

## 0.1.1, 27 December 2026

Bug fixes. Programs and their speed stay the same; updating is recommended.

- `for x, y in zip(xs, generator())`: when the generator changed `xs`, the loop missed elements or stopped with an access violation. It now takes every element at the moment when Python does.
- `x, y = xs[0], xs[9]` inside of `try`: when the second value raises, `x` keeps its old value.
- `iter(obj)` no longer runs the whole `__iter__` generator at once.
- A loop notices when `other.remove(x)` changes its list through an `__eq__` of the program.
- `min` and `max` no longer compare the first element with itself.
- Garbage collector: a long linked list could stay in memory although nothing referred to it any more.

## 0.1.0, 26 December 2026

The first public version.
