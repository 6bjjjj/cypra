# Changes

## 0.2.3, 2 January 2027

**Please update when your program changes environment variables while threads run.** On Linux a program that sets `os.environ` or calls `os.putenv` in one thread, while another one reads the environment, could crash; two small tests did so in 14 of 24 runs with 0.2.2. The check for data races did not see it, in no version before this one. Now the runtime puts these uses in order, and such a program is right on every system.

**A change that can break programs:** a C function of your own (`extern`) that is called in `parallel for`, `parallel [...]` or spawned code needs the word `threadsafe` now. See below.

**Please update when your program runs `http.Server` or reads JSON that others send.** In 0.1.x to 0.2.2 a client could stop or block such a program, or have one answer taken for two. Closed now, each with a test:

- `http.Server`: requests that a proxy in front of the server reads in another way (two lengths, a length together with chunks), control characters in headers and in the log, line ends in the text of an answer, clients that send or read very slowly, endless trailers, forms with millions of fields, and connections that cost more and more the more data the program holds.
- JSON that is nested so deeply that the stack is full raises a `RuntimeError` (`ValueError` when it is written). Until now it ended the program.
- The server is stricter: a client that sends two lengths, a length together with chunks, odd characters in the name of a header, two hosts, or a version other than HTTP/1.0 and 1.1 gets the answer 400. `form()` takes at most 10,000 fields (413).
- What remains is in the documents: there is no https, a handler that calls itself as deep as a visitor wants still ends the program, slow readers keep a thread on Windows and macOS, and thousands of long requests at the same time can leave a visitor without an answer.

New:

- **C functions say what they do to threads.** `extern "x.h" def f(a: ptr, n: int) -> int threadsafe changes a`: several threads may call `f` at the same time, and it writes into `a`. Without `threadsafe` a call in parallel code is a compile error, also through other functions and through function values. Until now the check took it for granted that C code keeps no state of its own. The functions of the library declare themselves in the same way; what belongs to one thread, such as the window, the fonts and the drawing with OpenGL, is refused in other threads now. The functions of `math.h` that only calculate need no word. The compiler believes the words, it does not read the C code.
- **`web`, a package for web sites**: components, forms, sortable tables, charts as SVG and movement, rendered on the server, and a server that sends strict security headers and refuses forged forms. Most pages need no script. It speaks `http` only and has no login, no limits for each visitor and no uploads; it was tested in Chromium. `examples/website.cyp` shows all of it.
- A `parallel for` that has to run in order on one core says so, with its line and the reason: `main.cyp:5: note: this parallel loop runs in order on one core: 'row' is part of 'GRID', which the loop uses, too`. This is decided when the loop starts, because only then it is known whether two names lead to the same list; until now nobody could see it. Each loop says it once, on standard error; `CYPRA_NOTES=off` turns it off. `cypra check --explain` lists the loops to which it may happen.
- A program whose `http.Server` has a handler that changes a list, an object or a counter from outside of it says so when the server starts: every connection has its own copy, so the others never saw the change. Until now this stood only in the documents.

Bug fixes:

- **Data races that the compiler or the library let through in 0.1.x to 0.2.2**, each with a test now:
  - A list that is given to a C function as an address (`ptr`) is checked like the list itself, also when the address goes through variables, functions and conditions. Until now a loop whose rounds all wrote into one list in this way was accepted. An address cannot be sent to another thread any more: the list could end before that thread used it.
  - Arrays of the module `gpu` in an ordinary `parallel for` (not a `@gpu` function) were not checked: `a[i % 8] += 1` was accepted and lost additions. Now the rules are those of lists.
  - `socket.recvfrom()` in several threads could name the sender of another packet.
  - One connection that one thread reads while another one writes: in a program that had started a `threading.Thread`, reading could end with `TimeoutError` although no limit was set.
  - `f.seek()`, `f.truncate()` and `f.readline()` of a binary file are refused in parallel code when other threads can see the file, as `f.read()` was before: a file has one position. `contextlib.redirect_stdout` is refused there, too, because it takes the output of all threads.
  - Two threads that waited with `pygame.time.wait()` at once could wait for ever on Windows.
  - A function that is given to embedded Python (`import python...`) or to a C function, also inside of a list or an object, and starts a task: the task could read a constant of the program before it had its value. A few programs without a race are refused now, too: when another function of the same type starts a task and the constant gets its value further down. Giving it its value first helps.
  - Smaller ones, in the tables of `subprocess`, `getpass`, `signal`, `gpu` and `pygame.mixer` and in the texts of system errors.
- `signal.raise_signal()` in a task did not reach the main thread. It does now.
- When a program used embedded Python for the first time behind `atexit.register()` or `Thread.start()`, the functions of `atexit` did not run at its end, and threads were not waited for.
- A program with embedded Python could crash at its end while a task that nobody had waited for still read a large list, or still used a channel of the main program.
- A list of functions that is given to embedded Python ended the compiler with an internal error. It is an ordinary error now: a function can only be passed on its own.
- On Windows a program that `subprocess` had started and whose own child still held its output could stop other threads for seconds when it was cleaned up.
- `http.Server` names `HEAD` among the allowed methods in an answer 405.
- A folder named `web`, or like another package of the library, somewhere above the program is no longer taken for the package. One beside the program is.
- **Values given to a constructor could be ignored without a word.** `def __init__(self, items=None): self.items = items if items is not None else []`: when the first object of the program was made without `items`, the compiler took `items` for `None` in every later one, too, and `Bag([1, 2])` was empty. The same for `x if x is None else ...` in a function that gets an element of a list which is still empty.
- **What a class stores before `super().__init__()` was lost** when the class above has a value of the same name: with `size = 3` there, `self.size = size; super().__init__()` left 3 in the object.
- In a `.py` file `self.message = ...` in an exception class is an attribute of its own, as in Python. Up to 0.2.2 it replaced the text of the exception, so `str(e)` was wrong after `super().__init__(f"{code}: {message}")`. In a `.cyp` file `message` is the text.
- `None in row` was false for a tuple or a list with values of several types that holds `None`.
- `self.__dict__.update(...)`, `self.__dict__["x"] = 1` and the same with `vars(self)` changed nothing. They are compile errors now.
- **`isinstance` could take the wrong branch without a word.** `xs = []`, then a function that asks `isinstance(x, int)` for the elements of `xs`, and only further down `xs.append(3)`: the question was answered before the type was known, and the answer was no. The same for dictionaries, attributes and variables that are empty or `None` at first, for `hasattr`, `getattr` with a default and `callable`, and for an empty `()` or `[]` anywhere in the program next to real values. Now the compiler checks the program again when it learns the type later, and where that does not help it is a compile error. 0.1.x to 0.2.2 have this fault.
- **Whole numbers in a list could become floats.** `xs = []`, then `for x in xs: if x > 0.5`, or an `x` that also runs through a list of floats, and only further down `xs.append(3)`: the list was taken for a list of floats, and 3 became 3.0; `True` became 1 in the same way. A use is only a guess now: when a value of another type is stored, the program is checked again with that type. A list that gets whole numbers and floats is a list of floats, as before. 0.1.x to 0.2.2 have this fault.
- **`pick("a")(1, 2)` did not run `pick`** when the compiler knew from the type which function comes back: `jobs.pop()()` removed nothing, a counter in `pick` stayed as it was, and `table["-"](1, 1)` raised no `KeyError`. Now what gives the function is evaluated first, as in Python. 0.1.x to 0.2.2 have this fault.
- `type(a) is type(b)` could be false for two objects of the same class: in `.py` files when the name of the class has seven letters or more, in `.cyp` files from sixteen on. `==` was right.
- A subclass that gives the parameters of a method another order, `f(self, a, b)` and `f(self, b, a)`: `x.f(a=1, b=2)` through a variable of the base class mixed the two up. The compiler refuses such a call now.
- `isinstance(x, list)`, and `dict`, `set` and `tuple`, was always false for a variable that may also be `None`.
- `"\012"` and `"\033[1m"`: a backslash with one to three octal digits is one character, as in Python. 0.1.x to 0.2.2 read only `\0` and left the other digits in the text, so a program that prints colours with `\033[` printed them wrong.
- `SIZE = 3` in the body of a `NamedTuple` belongs to the class. 0.1.x to 0.2.2 made it one more element of every tuple, so `print`, `==`, unpacking and `_fields` were wrong.
- **`cfg.get("port") is None` was false for a `null` in a JSON document**, so a program took `null` for a value. It is true now, as in Python, and so are `None == v`, `v in (None, "")`, `xs.count(None)` and a list with `null` compared with one that has `None`. 0.1.x to 0.2.2 have this fault.
- `port: int | None = doc["port"]` raised a `TypeError` for `null`, and so did an argument or a comparison of that type. `null` is `None` there, too.
- `count()` and `index()` of a tuple did not see elements that may be `None`, or that come out of a JSON document: with `def find(n) -> int | None`, `(find(5), 3).count(5)` was 0.
- A value that may be `None` can be compared with a number of another kind: `n == 1.0` for `n: int | None` was refused, and `n in (1.0, 2.5)` ended with C code that does not compile.
- `f"{cfg.get('host')}"` raised a `TypeError` in 0.2.2: the text of a value of JSON, a `Decimal` or a date that may also be `None`.
- `a.keys() == b.keys()` and `a.items() == b.items()` depended on the order of the entries, and `<=`, `<`, `>=` and `>` compared lists. They compare sets now, as in Python, also in a chain and for `defaultdict`, `OrderedDict`, `Counter` and objects out of JSON.
- `d.keys() == {"a", "b"}` was false in `.py` files and a compile error in `.cyp` files. `keys()` and `items()` can be compared with sets now.
- `iter(d.values())` and `iter(d.items())` went over a copy: the error for a dict that changes its size on the way was missing, and `next(iter(d.values()))` took time for the whole dict. A dict used as a queue, whose oldest key is taken out again and again, took time for every key that had been there.
- `json`: `dumps(..., sort_keys=True)` sorts keys that are numbers by their size, no longer as texts, where 10 came before 9. `v.extend(v)` and `v += v` of a list out of JSON went on until the memory was full. Large whole numbers are compared with floats exactly, `-v` of `0.0` is `-0.0`, and keys that are not finite are written as in Python; `allow_nan=False` refuses them, except in a dict whose values have several types. The key `None` is written as `null`, no longer as `None`, and a member of `class Kind(str, Enum)` as its text, no longer as `Kind.A`.
- `v.get(3)`, `3 in v`, `v.pop(3)` and `v[3]` for an object out of JSON: a key that is no text is missing there, as in Python. A program that writes such a document itself, `{"limits": {1: "low"}, "name": "x"}`, gets a `TypeError` for `doc["limits"].get(1)`, because the key is a text there: ask for `"1"`. Up to 0.2.2 such a line with a number was an error of the compiler.
- A program with a text such as `"see cy_sums_f64"`, the name of a function inside the runtime, could not be built.
- `array("q")` raised an `OverflowError` for every number.
- A thread with a name of its own no longer counts for the names `Thread-1`, `Thread-2` of the others.
- On Windows one of two programs that were started at the same moment right after an installation could end with `cannot write ahead.h: Access is denied`.
- A program that starts a `threading.Thread` and has a constant whose value comes from `hashlib`, or from another function that calls a function value, could be refused: "it may be assigned while the task is running". The compiler took any function of the program for the one that is called; now only those of the right type count.
- A program close to its limit of memory could get a `MemoryError` although most of its memory was free.
- Two threads could fill the tables for letters outside ASCII and for powers of ten at the same moment, and one could read how much memory a place in the program needs while another one noted it. The values were the same or only a hint for the collector, so no result was wrong, but by the rules of C these were data races.

Also: `http.Server` needs fewer system calls and instructions for a request, printing deeply nested values takes linear time, and functions that only put a text together write into the text of their caller.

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
