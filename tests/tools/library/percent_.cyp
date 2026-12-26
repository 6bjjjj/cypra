import sys
def percent(f: str, k: str) -> str:
    if k == "int": return f % 7
    if k == "text": return f % "xy"
    if k == "dict": return f % {"a": 1, "b": 2}
    if k == "empty": return f % dict[str, int]()
    if k == "list": return f % [3, 4]
    if k == "tuple1": return f % (5,)
    if k == "tuple2": return f % (6, "z")
    if k == "tuple0": return f % ()
    if k == "bool": return f % True
    if k == "bools": return f % (False, True, 2.5)
    return f % {8}
def braces(f: str, k: str) -> str:
    if k == "bool": return f.format(True, False, True, True)
    if k == "int": return f.format(1, -2, 3, 4)
    if k == "real": return f.format(1.5, -2.0, 1e20, 4.0)
    return f.format("a", "it's", "", "z")
def show(spec: str, v: str) -> str:
    if v == "True" or v == "False": return format(v == "True", spec) + "|" + f"{v == 'True':{spec}}"
    if v == "ab": return format(v, spec) + "|" + f"{v:{spec}}"
    if "." in v: return format(float(v), spec) + "|" + f"{float(v):{spec}}"
    return format(int(v), spec) + "|" + f"{int(v):{spec}}"
for line in open(sys.argv[1], encoding="utf-8"):
    p = line.rstrip("\n").split("\t")
    try: print(repr(percent(p[1], p[2]) if p[0] == "P" else braces(p[1], p[2]) if p[0] == "B" else show(p[1], p[2])))
    except (TypeError, ValueError, KeyError) as e: print(f"{type(e).__name__}: {e}")
