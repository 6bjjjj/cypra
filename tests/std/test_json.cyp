import json, os
from collections import Counter, defaultdict
from json import Value
extern def cys_tempdir() -> str
extern def cys_pid() -> int
extern def cys_remove(path: str)

def problem(text: str) -> str:
    try: json.loads(text)
    except json.JSONDecodeError as e: return str(e)
    return "accepted"

test "values of every kind":
    v = json.loads(' {"a": [1, -2.5, "x"], "t": true, "f": false, "n": null, "o": {"k": {}}, "e": []} ')
    assert v["a"][0].as_int() == 1 and v["a"][1].as_float() == -2.5 and v["a"][2].as_str() == "x"
    assert v["a"][-1].as_str() == "x"
    assert v["t"].as_bool() and not v["f"].as_bool() and v["n"].is_null()
    assert [x.kind() for x in v.values()] == ["array", "bool", "bool", "null", "object", "array"]
    assert v.keys() == ["a", "t", "f", "n", "o", "e"]
    assert len(v) == 6 and len(v["a"]) == 3 and len(v["o"]["k"]) == 0
    assert json.loads("5") == Value.Int(5) and json.loads('"s"') == Value.Str("s") and json.loads(" null ").is_null()
    match v["a"]:
        case List([Int(n), *_]): assert n == 1
        case _: assert False

test "comfortable access":
    v = json.loads('{"port": 80, "tags": ["a", "b"], "user": {"name": "Ali"}}')
    assert v.get("port")!.as_int() == 80 and v.get("nope") is None
    assert v.get("host")?.as_str() ?? "localhost" == "localhost"
    assert "port" in v and "host" not in v and "a" in v["tags"] and "c" not in v["tags"]
    assert [t.as_str() for t in v["tags"]] == ["a", "b"]
    assert [k.as_str() for k in v] == ["port", "tags", "user"]
    assert sorted([k for k, _ in v.items()]) == ["port", "tags", "user"]
    v["port"] = 8080
    v["new"] = ["x", "y"]
    v["tags"][0] = 1.5
    v["user"]["name"] = "Sara"
    v["tags"].as_list().append(Value.Null)
    del v["new"].as_list()[0]
    assert json.dumps(v) == '{"port": 8080, "tags": [1.5, "b", null], "user": {"name": "Sara"}, "new": ["y"]}'
    del v["tags"]
    assert "tags" not in v
    if v: pass
    else: assert False
    assert not json.loads("[]") and not json.loads("0") and not json.loads('""') and not json.loads("null")

test "wrong access":
    def message(f: fn() -> int) -> str:
        try: f()
        except (TypeError, KeyError, IndexError) as e: return f"{type(e)}: {e}"
        return ""
    v = json.loads('{"n": 1, "a": [1], "s": "text"}')
    assert message(lambda: v["s"].as_int()) == "TypeError: expected an int, but this JSON value is a string: \"text\""
    assert message(lambda: v["n"]["x"].as_int()) == "TypeError: expected an object, but this JSON value is an int: 1"
    assert message(lambda: v["a"].as_int()) == "TypeError: expected an int, but this JSON value is an array: [1 items]"
    assert message(lambda: v.as_int()) == "TypeError: expected an int, but this JSON value is an object: {3 keys}"
    assert message(lambda: v["zz"].as_int()).startswith("KeyError")
    assert message(lambda: v["a"][5].as_int()).startswith("IndexError")
    assert message(lambda: len(v["n"])).startswith("TypeError")
    assert message(lambda: json.loads("1.5").as_int()).startswith("TypeError: expected an int, but this JSON value is a float: 1.5")

test "numbers":
    v = json.loads("[0, -0, 9223372036854775807, -9223372036854775808, 9223372036854775808, 1e3, 1E-2, 0.1, 123456789012345678, 1.7976931348623157e308, 5e-324, 1e999, -0.0]")
    assert v[2].as_int() == 9223372036854775807 and v[3].as_int() == -9223372036854775807 - 1
    assert v[4].as_float() == 9223372036854775808.0 and v[5].as_float() == 1000.0 and v[6].as_float() == 0.01
    assert v[8].as_int() == 123456789012345678
    assert json.dumps(v) == "[0, 0, 9223372036854775807, -9223372036854775808, 9.223372036854776e+18, 1000.0, 0.01, 0.1, 123456789012345678, 1.7976931348623157e+308, 5e-324, Infinity, -0.0]"
    assert json.loads("NaN").as_float() != json.loads("NaN").as_float()
    assert json.loads("[Infinity, -Infinity]")[1].as_float() < 0.0

test "equality":
    assert json.loads('{"a": [1, {"b": null}], "c": "x"}') == json.loads('{"c": "x", "a": [1.0, {"b": null}]}')
    assert json.loads("[1, 2]") != json.loads("[1]") and json.loads("1") == json.loads("true") and json.loads("2") != json.loads("true") and json.loads('"1"') != json.loads("1")

test "strings":
    v = json.loads(r'"a\"\\\/\b\f\n\r\t\u0041\u00e9\u6f22\ud83d\ude00é漢😀"')
    assert v.as_str() == "a\"\\/\x08\x0c\n\r\tAé漢😀é漢😀"
    assert json.dumps(v) == r'"a\"\\/\b\f\n\r\tA\u00e9\u6f22\ud83d\ude00\u00e9\u6f22\ud83d\ude00"'
    assert json.dumps(v, ensure_ascii=False) == r'"a\"\\/\b\f\n\r\tAé漢😀é漢😀"'
    assert json.loads(json.dumps(v)) == v
    assert json.dumps("\x00\x1f\x7f\u2028") == r'"\u0000\u001f\u007f\u2028"'
    assert json.loads(r'"\ud800x\udc00"').as_str() == "\ufffdx\ufffd"
    assert json.loads('["é", "ab", "漢字", {"ключ": "z"}, "end"]')[3]["ключ"].as_str() == "z"
    assert json.loads('["é", "ab", "漢字", {"ключ": "z"}, "end"]')[4].as_str() == "end"

test "errors have the position":
    assert problem("") == "Expecting value: line 1 column 1 (char 0)"
    assert problem("[1, 2") == "Expecting ',' delimiter: line 1 column 6 (char 5)"
    assert problem("[1,]") == "Expecting value: line 1 column 4 (char 3)"
    assert problem('{"a" 1}') == "Expecting ':' delimiter: line 1 column 6 (char 5)"
    assert problem("{a: 1}") == "Expecting property name enclosed in double quotes: line 1 column 2 (char 1)"
    assert problem('{"a": 1,}') == "Expecting property name enclosed in double quotes: line 1 column 9 (char 8)"
    assert problem('{"é": 1,\n "b": tru}') == "Expecting value: line 2 column 7 (char 15)"
    assert problem("1 2") == "Extra data: line 1 column 3 (char 2)"
    assert problem("01") == "Extra data: line 1 column 2 (char 1)"
    assert problem('"abc') == "Unterminated string starting at: line 1 column 1 (char 0)"
    assert problem('"a\nb"') == "Invalid control character at: line 1 column 3 (char 2)"
    assert problem(r'"\x"') == "Invalid \\escape: line 1 column 2 (char 1)"
    assert problem(r'"\u12g4"') == "Invalid \\uXXXX escape: line 1 column 3 (char 2)"
    assert problem("\ufeff[]") == "Unexpected UTF-8 BOM (decode using utf-8-sig): line 1 column 1 (char 0)"
    try: json.loads("[1,\n2,\n x]")
    except json.JSONDecodeError as e:
        assert e.msg == "Expecting value" and e.lineno == 3 and e.colno == 2 and e.pos == 8 and e.doc == "[1,\n2,\n x]"
    ok = False
    try: json.loads("{")
    except ValueError: ok = True
    assert ok

test "dumps of Cypra data":
    assert json.dumps({"ok": True, "no": False}) == '{"ok": true, "no": false}'
    assert json.dumps({"a": [1, 2], "b": []}) == '{"a": [1, 2], "b": []}'
    assert json.dumps([[1.0, 2.5], [1e100]]) == "[[1.0, 2.5], [1e+100]]"
    assert json.dumps("x") == '"x"' and json.dumps(3) == "3" and json.dumps(-2.0) == "-2.0" and json.dumps(True) == "true"
    empty: dict[str, int] = {}
    assert json.dumps(empty) == "{}" and json.dumps(empty, indent=4) == "{}"
    mixed = json.of({"id": json.of(1), "name": json.of("Ali"), "none": Value.Null})
    assert json.dumps(mixed) == '{"id": 1, "name": "Ali", "none": null}'

test "layout":
    v = json.loads('{"b": [1, {"x": null}], "a": {}, "c": []}')
    assert json.dumps(v, indent=2) == '{\n  "b": [\n    1,\n    {\n      "x": null\n    }\n  ],\n  "a": {},\n  "c": []\n}'
    assert json.dumps(v, sort_keys=True) == '{"a": {}, "b": [1, {"x": null}], "c": []}'
    assert json.dumps(v, separators=(",", ":")) == '{"b":[1,{"x":null}],"a":{},"c":[]}'
    assert json.dumps([1, 2], indent=0) == "[\n1,\n2\n]"
    ok = False
    try: json.dumps(float("nan"), allow_nan=False)
    except ValueError: ok = True
    assert ok

class Point:
    x: int
    y: int
    def to_json(self) -> Value: return json.of({"x": self.x, "y": self.y})

test "several values in one text":
    d = json.JSONDecoder()
    text = '{"é": "漢字"}[1] "x"\n3.5 true'
    out: list[(str, int)] = []
    pos = 0
    while pos < len(text):
        if text[pos].isspace():
            pos += 1
            continue
        v, pos = d.raw_decode(text, pos)
        out.append((str(v), pos))
    assert out == [("{'é': '漢字'}", 11), ("[1]", 14), ("x", 18), ("3.5", 22), ("True", 27)]
    v, pos = d.raw_decode(text, 11)     # back again
    assert v[0].as_int() == 1 and pos == 14
    v, pos = d.raw_decode("12 rest")
    assert v.as_int() == 12 and pos == 2
    messages: list[str] = []
    for s, at in [(" 1", 0), ("ab", 1), ("[1,", 0), ("1", 1), ("1", 5)]:
        try: d.raw_decode(s, at)
        except json.JSONDecodeError as e: messages.append(e.message)
    assert messages == ["Expecting value: line 1 column 1 (char 0)", "Expecting value: line 1 column 2 (char 1)", "Expecting value: line 1 column 4 (char 3)",
                        "Expecting value: line 1 column 2 (char 1)", "Expecting value: line 1 column 6 (char 5)"]
    many = "[1]" * 50000
    n = pos = 0
    while pos < len(many):
        v, pos = d.raw_decode(many, pos)
        n += v[0].as_int()
    assert n == 50000
    assert d.decode(" [] ") == Value.List([])

test "classes with to_json":
    assert json.dumps(Point(1, 2)) == '{"x": 1, "y": 2}'
    assert json.dumps({"p": [Point(1, 2), Point(3, 4)]}) == '{"p": [{"x": 1, "y": 2}, {"x": 3, "y": 4}]}'

test "optionals, tuples, keys and other containers":
    a: int? = 3
    b: str? = None
    c: list[int?]? = [1, None]
    p: Point? = Point(1, 2)
    assert json.dumps([json.of(a), json.of(b), json.of(c), json.of(p)]) == '[3, null, [1, null], {"x": 1, "y": 2}]'
    v = json.loads("{}")
    v["a"] = b
    v["b"] = a
    assert json.dumps(v) == '{"a": null, "b": 3}'
    assert json.dumps((1, 2)) + json.dumps({"at": [(1, 2), (3, 4)]}) == '[1, 2]{"at": [[1, 2], [3, 4]]}'
    assert json.dumps({1: "a", -2: "b"}) + json.dumps({1.5: 1}) + json.dumps({True: 1, False: 0}) == '{"1": "a", "-2": "b"}{"1.5": 1}{"true": 1, "false": 0}'
    groups = defaultdict(list)
    groups["x"].append(1)
    assert json.dumps(groups) + json.dumps(Counter("aba".split("b"))) == '{"x": [1]}{"a": 2}'
    assert json.dumps([json.of(None), json.of(1)]) == "[null, 1]"
    v["n"] = None
    assert v["n"].is_null()

test "deep and large input":
    n = 200000
    v = json.loads("[" * n + "]" * n)
    depth = 0
    while len(v) > 0:
        v = v[0]
        depth += 1
    assert depth == n - 1
    ok = False
    loop = Value.List([])
    loop.as_list().append(loop)
    try: json.dumps(loop)
    except ValueError: ok = True
    assert ok
    big = json.of([{"id": i, "sq": i * i} for i in range(20000)])
    text = json.dumps(big)
    assert json.loads(text) == big and len(text) > 500000
    assert problem("[" * n).startswith("Expecting value")

test "files":
    path = f"{cys_tempdir()}/cypra_json_test_{cys_pid()}.json"
    with open(path, "w") as f: json.dump({"a": ["é"]}, f, ensure_ascii=False)
    with open(path) as f: assert json.load(f)["a"][0].as_str() == "é"
    cys_remove(path)

def parse_id(text: str) -> int: return json.loads(text)["id"].as_int()
test "in other threads":
    tasks = [spawn parse_id(f'{{"id": {i}}}') for i in range(4)]
    assert [t.join() for t in tasks] == [0, 1, 2, 3]

test "literals with values of different types":
    v = {"name": "Ali", "sizes": [1, 2], "ok": True, "none": None, "deep": {"a": 1, "b": "x"}}
    assert json.dumps(v) == '{"name": "Ali", "sizes": [1, 2], "ok": true, "none": null, "deep": {"a": 1, "b": "x"}}'
    assert str(v) == "{'name': 'Ali', 'sizes': [1, 2], 'ok': True, 'none': None, 'deep': {'a': 1, 'b': 'x'}}"
    assert json.dumps([1, "a", 2.5, None, [True]]) == '[1, "a", 2.5, null, [true]]'
    n, s = 3, "t"
    assert json.dumps({"n": n, "s": s}) == '{"n": 3, "s": "t"}'
    same = {"a": 1, "b": 2}
    assert same["a"] + same["b"] == 3

test "values work like plain data":
    v = json.loads('{"name": "Sara", "age": 30, "price": 2.5, "tags": ["x"]}')
    name: str = v["name"]
    age: int = v["age"]
    assert name == "Sara" and age == 30 and v["name"] == "Sara" and v["age"] > 18 and not v["age"] > 40 and v["price"] * 2 == 5.0
    assert v["age"] + 1 == 31 and 1 + v["age"] == 31 and v["name"] + "!" == "Sara!" and v["age"] / 4 == 7.5 and v["age"] // 4 == 7
    assert v["name"].upper() == "SARA" and f"{v['name']} {v['age']}" == "Sara 30" and int(v["price"]) == 2 and v.get("none", 5) == 5
    v["tags"].append("y")
    v["tags"].append(3)
    assert json.dumps(v["tags"]) == '["x", "y", 3]'
    def wrong() -> str:
        try: return str(v["name"] - 1)
        except TypeError as e: return e.message
    assert wrong() == "unsupported operand type(s) for -: 'str' and 'int'"

test "bytes":
    assert json.loads(b'{"a": [1, "\xd8\xa8"]}')["a"][1].as_str() == "ب" and json.loads(b"\xef\xbb\xbf[1]")[0].as_int() == 1
    assert problem("\ufeff[1]").startswith("Unexpected UTF-8 BOM")
test "numbers at the edges":
    for t in ["9223372036854775807", "-9223372036854775808", "0", "-0", "1000000000000000000"]: assert json.loads(t).kind() == "int" and str(json.loads(t).as_int()) == str(int(t))
    for t in ["9223372036854775808", "-9223372036854775809", "18446744073709551616", "123456789012345678901234567890"]: assert json.loads(t).kind() == "float" and json.loads(t).as_float() == float(t)
    for t in ["0.1", "1e23", "8.5e-324", "1.7976931348623157e308", "2.2250738585072011e-308", "9007199254740993.0", "0.000001", "123456789.123456789", "1E5", "-0.0", "1e400"]:
        assert repr(json.loads(t).as_float()) == repr(float(t)) and (t == "1e400" or json.dumps(json.loads(t)) == repr(float(t)))
    assert problem("01").startswith("Extra data") and problem("1.").startswith("Extra data") and problem("-").startswith("Expecting value") and problem("1e+").startswith("Extra data") and problem(".5").startswith("Expecting value")
    assert json.loads("[-Infinity, Infinity]")[0].as_float() == -float("inf")
test "long texts and escapes at every place":
    for n in range(40):
        s = "x" * n + "\"\\\n\x01é😀" + "y" * (40 - n)
        for ascii in [True, False]:
            t = json.dumps(s, ensure_ascii=ascii)
            assert json.loads(t).as_str() == s and json.loads(t.encode()).as_str() == s and t.isascii() == ascii
        assert problem("\"" + "x" * n + "\n\"") == f"Invalid control character at: line 1 column {n + 2} (char {n + 1})" and problem("\"" + "x" * n) == "Unterminated string starting at: line 1 column 1 (char 0)"
struct Item:
    id: int
    price: float = 0.5
class Tree:
    value: int
    kids: list[Tree] = []
test "directly into types":
    items: list[Item] = json.loads('[{"id": 1}, {"price": 2, "id": 7, "more": {"x": [1, 2]}}]')
    assert len(items) == 2 and items[0].price == 0.5 and items[1].id == 7 and items[1].price == 2.0 and json.dumps(items) == '[{"id": 1, "price": 0.5}, {"id": 7, "price": 2.0}]'
    t = json.loads[Tree]('{"kids": [{"value": 2, "kids": [{"value": 3}]}], "value": 1}')
    assert t.kids[0].kids[0].value == 3 and json.dumps(t) == '{"value": 1, "kids": [{"value": 2, "kids": [{"value": 3, "kids": []}]}]}'
    n = 0
    try: json.loads[Item]('{"price": 1}')
    except json.JSONDecodeError as e:
        assert "Missing 'id' of Item" in str(e)
        n += 1
    assert n == 1

class Nested:
    next: Nested?
    kids: list[Nested]
def typed(s: str) -> int:
    x: Nested = json.loads(s)
    n = 0
    y: Nested? = x
    while y is not None:
        n += 1
        y = y.next
    return n
def tried(f) -> str:
    try: return str(f())
    except RuntimeError as e: return str(e).split(":")[0]
    except ValueError as e: return "ValueError"
test "a visitor of a server decides how deep his data is nested":
    # a full stack would end the program, so what goes as deep as the data raises before that
    full = "maximum recursion depth exceeded"
    def both(n: int) -> list[Value]: return [json.loads("[" * n + "]" * n), json.loads('{"a":' * n + "1" + "}" * n)]
    for v in both(20000 if os.getenv("CY_GC_STRESS") is None else 500):
        w = json.loads(json.dumps(v))
        assert str(v).replace("'", '"').replace(" ", "") == json.dumps(v, separators=(",", ":")) == json.dumps(v, sort_keys=True, separators=(",", ":"))
        assert v == w and not v != w
    if os.getenv("CY_GC_STRESS") is not None: return                        # a collection at every step looks through the whole stack each time: that takes hours
    for v, w in zip(both(3_000_000), both(3_000_000)):
        assert tried(lambda: str(v)) == full and tried(lambda: v == w) == full
        assert tried(lambda: json.dumps(v)) in [full, "ValueError"] and tried(lambda: json.dumps(v, sort_keys=True)) in [full, "ValueError"]
        assert str(json.of([1, "a"])) == "[1, 'a']"                         # and the program goes on
    n = 3000
    assert typed('{"kids":[],"next":' * n + "null" + "}" * n) == n
    n = 2_000_000
    assert tried(lambda: typed('{"kids":[],"next":' * n + "null" + "}" * n)) == full
    assert tried(lambda: typed('{"next":null,"kids":[' * n + "]}" * n)) == full
    # what holds itself
    loop = Value.List([Value.Int(1)])
    loop.as_list().append(loop)
    assert str(loop) == "[1, [...]]" and str([loop]) == "[[1, [...]]]"
    round = json.loads('{"b": [2]}')
    round["a"] = round
    assert str(round) == "{'b': [2], 'a': {...}}"
    assert str(json.loads('{"it\'s": ["a\\nb", 1.5, true, null, {}, []]}')) == """{"it's": ['a\\nb', 1.5, True, None, {}, []]}"""
