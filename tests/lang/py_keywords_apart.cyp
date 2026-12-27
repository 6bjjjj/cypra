# **kwargs with an object beside numbers and texts: a loop over them sees every value with its own type
class Look:
    rules: dict[str, str]
    def __init__(self, rules: dict[str, str]) -> None: self.rules = rules

def css(**rules) -> str:
    out: list[str] = []
    for name, value in rules.items():
        if isinstance(value, Look): out.append(name + "(" + ";".join([f"{k}:{v}" for k, v in value.rules.items()]) + ")")
        elif isinstance(value, int): out.append(f"{name}:{value}px")
        else: out.append(f"{name}:{value}")
    return " ".join(out)
def box(text: str, **rules) -> str: return f"<{text} {css(**rules)}>"
def first(**kw) -> str:
    for name, value in kw.items():
        if isinstance(value, Look): break
        if name == "skip": continue
        print("saw", name, value)
    else: return "no look"
    return name
def names(**kw) -> list[str]:
    out: list[str] = []
    for k in kw: out.append(k)
    return out
def calls(**kw) -> int:
    n = 0
    for v in kw.values():
        if callable(v): n += v(2)
        else: n += v
    return n
def kept(**kw) -> int: return len(kw)

red = Look({"color": "red"})
print(css(size=3, hover=red, color="blue", width=1.5))
print(box("a", hover=red, size=4), box("b", size=4), box("c", hover=red), box("d"))
print(first(a=1, skip="x", b=red, c=2), first(a=1, b=2), first(a=red, b="x"))
print(names(a=red, b=1), names(a=1, b=2), names())
print(calls(a=lambda x: x * 5, b=3), calls(a=1, b=2), kept(a=1, b=2))
