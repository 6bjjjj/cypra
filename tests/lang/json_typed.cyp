# JSON read directly into the types of the program, and written from them
import json
from dataclasses import dataclass
struct Point:
    x: float
    y: float
    name: str = "none"
class Shape:
    points: list[Point]
    tags: dict[str, int] = {}
    parent: Shape? = None
    size: (int, float)? = None
@dataclass(frozen=True)
class Fixed:
    id: int
    ok: bool = True
class Box[T]:
    items: list[T]
    first: T?
text = '[{"x": 1.5, "y": 2, "extra": [1, {"a": null, "b": [[], {}, "\\n"]}, -1e3]}, {"y": -3e2, "x": 0.1, "name": "a\\u0628\\n\\"q"}]'
ps: list[Point] = json.loads(text)
print(ps)
print(json.dumps(ps))
print(json.dumps(ps[1], ensure_ascii=False, separators=(",", ":")))
s = json.loads[Shape]('{"points": [], "parent": {"points": [{"x": 1, "y": 2}], "tags": {"k": 5}}, "size": [3, 4]}')
print(json.dumps(s))
print(json.dumps(s.parent, indent=1))
fs: list[Fixed] = json.loads('[{"id": 1}, {"ok": false, "id": 2}]')
print(fs[0].ok, fs[1].ok, fs[1].id)
box: Box[int] = json.loads('{"items": [1, 2], "first": null}')
print(box.items, box.first is None)
d: dict[int, list[bool]] = json.loads(b'{"1": [true, false], "2": []}')
print(d)
small: list[u8] = json.loads("[0, 255]")
print(len(small), small[1])
none: list[int]? = json.loads("null")
print(none is None)
values: dict[str, json.Value] = json.loads('{"a": 1, "b": [1, "x"]}')
print(values["b"][1])
pairs = json.loads[list[(str, int)]]('[["a", 1], ["b", 2]]')
print(pairs)
tree = json.loads('{"a": [1, 2.5]}')
print(tree["a"][1])
for bad in ['[{"x": 1}]', '[{"x": "a", "y": 1}]', '[1]', '[{"x": 1, "y": 2},]', '{}', '[{"x": 1, "y": 2}] 3', '[{"x": 1, "y": 2, "z": [1 2]}]', '[{"x": 1, "y": 2, "z": tru}]', '[{"x": null, "y": 1}]', '']:
    try:
        q: list[Point] = json.loads(bad)
        print("accepted", q)
    except json.JSONDecodeError as e: print(e)
for bad in ['[256]', '[-1]', '[1.5]', '[12345678901234567890]']:
    try:
        r: list[u8] = json.loads(bad)
        print("accepted", len(r))
    except (ValueError, OverflowError) as e: print(e)
