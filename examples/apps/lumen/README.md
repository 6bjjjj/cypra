# Lumen: an interpreter for a small language

A scripting language with numbers, strings, lists, maps, first-class functions and closures, in one file: a tokenizer, a
recursive-descent parser and a tree-walking evaluator. It shows enums with `match`, recursive types, generators, closures
stored in objects, exceptions with extra fields, and `test` blocks.

```
cypra run lumen.cyp closures.lum      run a script
cypra run lumen.cyp primes.lum        a bit of arithmetic
cypra run lumen.cyp                   interactive: an empty line runs what you typed
cypra test lumen.cyp                  the tests
cypra build lumen.cyp -o lumen        a standalone program
```

The language:

```
let n = 5;                           numbers, "strings", true, false, nil, [lists], {"maps": 1}
fn add(a, b) { return a + b; }       also as a value: fn(x) { return x * x; }
if n > 3 { print "big"; } else { print "small"; }
while n > 0 { n = n - 1; }
for x in [1, 2, 3] { if x == 2 { continue; } print x; }
person.age = person["age"] + 1;
```

Built-in functions: `len str type push range keys floor`. A mistake in a script is reported with its line, for example
`EvalError, line 3: index 1 out of range for list of 1`, and the exit status is 1.
