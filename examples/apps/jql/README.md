# jql

A command-line tool that queries JSON with a small language in the style of [jq](https://jqlang.org). One file, no dependencies.

```
cypra build jql.cyp -o jql
./jql '.people[] | select(.age > 30) | {name, city: .address.city}' people.json
./jql -c '.people | group_by(.address.city) | map({city: .[0].address.city, n: length})' people.json
./jql -r '.people[].name' < people.json
cypra test jql.cyp
```

Or without building: `cypra run jql.cyp '.people | length' people.json`.

## The language

| Query | Meaning |
|---|---|
| `.`, `.name`, `."a b"`, `.[0]`, `.[-1]`, `.[2:5]`, `.[]`, `..` | the input, a field, an element, a slice, all elements, everything below |
| `a \| b`, `a, b` | feed the values of `a` into `b`; both one after the other |
| `[a]`, `{name, "x": a, (b): c}` | build arrays and objects |
| `+ - * / %`, `== != < <= > >=`, `and or not`, `a // b` | arithmetic also on strings, arrays and objects; `b` when `a` is null or false |
| `if a then b elif c then d else e end`, `a?` | conditions; ignore errors of `a` |
| `a as $x \| b`, `reduce a as $x (init; step)` | variables and folding |

Functions: `length keys values type not sort reverse add tostring tonumber ascii_upcase ascii_downcase floor to_entries from_entries
with_entries(f) any all first last flatten empty error recurse select(f) map(f) sort_by(f) group_by(f) unique unique_by(f) min max
min_by(f) max_by(f) has(k) join(s) split(s) startswith(s) test(re) range(n) range(a; b)`.

Options: `-c` one line per result, `-r` strings without quotes, `-s` all documents as one array, `-S` sorted keys, `--lines` one document
per line. Exit codes: 2 for unreadable input, 3 for a query that cannot be parsed, 5 for an error while it runs.

## What to look at in the source

* `enum Expr` is the syntax tree; it refers to itself and the compiler checks that `evaluate()` handles every variant.
* `evaluate()` is a recursive generator: a query yields any number of values, and nothing is computed that nobody asks for.
* `match` on pairs of `json.Value` keeps the type rules of `+`, `-` and indexing in one readable place.
