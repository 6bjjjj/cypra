# Changes

## 0.1.2 (in the source, not released yet)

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
