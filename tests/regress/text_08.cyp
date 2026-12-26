# expected: prints y (Python does); `optional or str` is a str, as it is with a plain "y" on the right
# happens:  t is a str?: "this value may be None, so '.lower()' is not safe". Only when the right side is a conditional expression
#           (it seems to take over the type str? that is expected from the left side)
d = {"a": "x"}
t = d.get("t") or ("y" if d else "z")
print(t.lower())
