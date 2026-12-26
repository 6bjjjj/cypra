# Every kind of json.Value goes through every question that all of them answer: a new kind that one `match` in json.cyp forgets does not pass here
import json
from json import Value

def tell(what: str, f: fn() -> str):
    try: print(f"  {what}: {f()}")
    except Exception as e: print(f"  {what}: {type(e)}: {e}")

kinds: list[Value] = [json.loads("null"), json.of(True), json.of(7), json.of(2.5), json.of("text"), json.loads("[1, \"a\"]"), json.loads("{\"k\": 1}"), json.of(b"ab")]
for v in kinds:
    print(v.kind(), v._type_name(), v.is_null())
    tell("str", lambda: str(v))
    tell("repr", lambda: repr(v))
    tell("bool", lambda: str(bool(v)))
    tell("len", lambda: str(len(v)))
    tell("int", lambda: str(int(v)))
    tell("float", lambda: str(float(v)))
    tell("f-string", lambda: f"{v}")
    tell("format", lambda: f"{v:>6}")
    tell("[0]", lambda: str(v[0]))
    tell("in", lambda: str("a" in v))
    tell("+", lambda: str(v + v))
    tell("+ 1", lambda: str(v + 1))
    tell("* 2", lambda: str(v * 2))
    tell("- 1", lambda: str(v - 1))
    tell("dumps", lambda: json.dumps(v))
    tell("equal", lambda: " ".join([str(v == w) for w in kinds]))
    for w in kinds:
        tell(f"< {w._type_name()}", lambda: str(v < w))
    tell("<= itself", lambda: str(v <= v))
    tell("> itself", lambda: str(v > v))
    tell(">= itself", lambda: str(v >= v))
    print("  copy:", v.copy() == v if v.kind() in ["array", "object"] else "-")
print(max([json.of(3), json.of(9), json.of(4)]), min([json.of("b"), json.of("a")]), sorted([json.of(3), json.of(2.5), json.of(False)]))
