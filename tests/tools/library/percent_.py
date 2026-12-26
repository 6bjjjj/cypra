# "..." % value and "{}".format(values) with a format that is only known at run time, and format() of bools, ints, floats and texts with a spec that may be empty
import json
def cases(R, n):
    for _ in range(n):
        if R.random() < .3:
            yield "F\t" + R.choice(["", "", ">6", "<6", "^7", "d", "05", "+", "x", ".2f", "s", ".1"]) + "\t" + R.choice(["True", "False", "7", "-3", "2.5", "ab"]); continue
        if R.random() < .2:
            yield "B\t" + "".join(R.choice(["a", "{{", "{}", "{!r}", "{!s:>7}", "{:>6}", "{:<6}|", "{:}"]) for _ in range(R.randint(1, 4))) + "\t" + R.choice(["bool", "int", "real", "text"]); continue
        f = "".join(R.choice(["a", " ", "%%", "%s", "%r", "%d", "%5s", "%-5s|", "%05d", "%x", "%.2f", "%+d", "%(a)s", "%(b)d", "%(c)s"]) for _ in range(R.randint(1, 4)))
        yield f"P\t{f}\t{R.choice(['int', 'text', 'dict', 'empty', 'list', 'tuple1', 'tuple2', 'tuple0', 'set', 'bool', 'bools'])}"
def known(case, x, y):
    if x.split(":")[0] == y.split(":")[0] and "Error" in x: return "another text of the error"
