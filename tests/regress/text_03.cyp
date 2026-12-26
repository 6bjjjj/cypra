# expected: prints 2 (the program is valid; the type of `counts` follows from counts["a"] += 1)
# happens:  "error: cannot infer the type of the type argument" at Counter(), but only because the caller uses the result
#           (len(f(..)), x.total(), x["a"]); with print(f(...)) or `if p is None:` alone it compiles.
#           It seems that p.t is still unknown (last = {} is filled below), so the loop body is put off, and the result type of f
#           is asked for too early. With counts = {} or [] in the place of Counter() it works.
from collections import Counter
class D:
    t: int
def f(days):
    last = {}
    counts = Counter()
    for d in days:
        p = last.get("a")
        if p is None or d.t - p.t > 3:
            counts["a"] += 1
        last["a"] = d
    return counts
print(len(f([D(1), D(9)])))
