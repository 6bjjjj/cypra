# partition() and split() refuse an empty separator, and rsplit() looks for overlapping separators from the right.
for sep in ["-", "", "--"]:
    for how in ["partition", "rpartition", "split", "rsplit", "rsplit 1"]:
        try:
            if how == "partition": print("a---b".partition(sep), b"a---b".partition(sep.encode()))
            elif how == "rpartition": print("a---b".rpartition(sep), b"a---b".rpartition(sep.encode()))
            elif how == "split": print("a---b".split(sep), b"a---b".split(sep.encode()))
            elif how == "rsplit": print("a---b".rsplit(sep), b"a---b".rsplit(sep.encode()), "a---b".rsplit(sep=sep))
            else: print("a---b".rsplit(sep, 1), b"a---b".rsplit(sep.encode(), 1))
        except ValueError as e: print(how, "error", e)
print("aaa".rsplit("aa"), "ababa".rsplit("aba"), "1::::2:::3".rsplit("::"), " a  b ".rsplit(), "".rsplit(","), ",".rsplit(","), "x".rsplit("xx"))
x = "abc"
print(x.startswith(("x", "a")), x.endswith(("c", "y")), x.startswith(()), ("a" in ("b", "a")))
for a, b in ((1, 0), (0, 0)):
    for k in range(4):
        try: print(a % b == 0 if k == 0 else a // b if k == 1 else a / b if k == 2 else a % b)
        except ZeroDivisionError as z: print(z)
