# Changes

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
