# JSON: parse text into a Value, look inside it, build one from Cypra data and write it out again.
#
#     import json
#     v = json.loads('{"name": "Ali", "tags": ["a", "b"], "age": 30}')
#     print(v["name"].as_str(), v["age"].as_int() + 1, [t.as_str() for t in v["tags"]])
#     print(json.dumps({"ok": [1, 2], "n": [3]}, indent=2))
#
# Differences from Python, because every expression has one static type:
#   * loads() returns the enum Value. It can be indexed, iterated, printed, compared and calculated with like the data in Python, and
#     becomes plain data where a str, int, float or bool is expected: name: str = v["name"]. as_int(), as_str(), as_list()... do the
#     same explicitly (TypeError when it is something else), or match on Value.Null, Bool, Int, Float, Str, List and Obj.
#   * A literal dict or list with values of different types is a Value: json.dumps({"name": "Ali", "tags": ["a"], "age": 30}).
#   * Where the program asks for a type, the text is read directly into it, without Values in between, and what does not fit is an error:
#         struct Point: x: float; y: float; name: str = ""
#         points: list[Point] = json.loads(text)           # or json.loads[list[Point]](text)
#     This works for str, numbers, bool, lists, sets, tuples, dicts, optionals, Value, and classes and structs without an __init__ of their
#     own. Names in the text that a class does not have are skipped; a field without a default has to be there.
#   * dumps() takes a Value or any int, float, bool, str, optional, list, tuple, dict, Counter, defaultdict or
#     OrderedDict of such, and objects: a class can have a method to_json(self) -> json.Value, otherwise its fields are written.
#   * loads() also takes bytes.
#   * JSONDecoder().raw_decode(text, pos) works as in Python; there are no hooks and no JSONEncoder.
#   * An integer that does not fit in 64 bits becomes a Float; a lone surrogate escape such as \ud800 becomes U+FFFD.
# Output is byte for byte what Python's json.dumps() prints for the same options.

from bits import u64_at as _word_at, lowest as _lowest
extern "bits.h" def cyb_text(s: str, k: int) -> u64 threadsafe
extern "bits.h" def cyb_key(s: str) -> u64 threadsafe
extern "bits.h" def cyb_key_mask(s: str) -> u64 threadsafe
extern "bits.h" def cyb_append(b: list[u8], x: u64, n: int) threadsafe changes b
extern def cys_json_keyed() threadsafe
extern def cys_json_has_keyed() -> bool threadsafe
extern "bits.h" def cyb_deep() threadsafe  # raises a RuntimeError when only little of the stack is left
extern "bits.h" def cyb_show_level() -> int threadsafe  # in how many containers whose text is being made are we?
extern "bits.h" def cyb_show_list(xs: list[Value]) -> bool threadsafe  # False: the text of this list is being made already, so it holds itself
extern "bits.h" def cyb_show_dict(d: dict[str, Value]) -> bool threadsafe
extern "bits.h" def cyb_show_end() threadsafe
from collections import Counter as _Counter, defaultdict as _defaultdict, OrderedDict as _OrderedDict

class JSONDecodeError(ValueError):
    msg: str = ""       # what is wrong, without the position
    doc: str = ""       # the text that was parsed
    pos: int = 0        # index in doc, then the same as line and column, both from 1
    lineno: int = 0
    colno: int = 0

enum Value:
    Null
    Bool(b: bool)
    Int(n: int)
    Float(x: float)
    Str(s: str)
    List(items: list[Value])
    Obj(fields: dict[str, Value])
    Bytes(b: list[u8])          # no JSON: [1, b"ab"], and what subprocess gives when only the running program knows whether it is text

    # "null", "bool", "int", "float", "string", "array", "object" or "bytes"
    def kind(self) -> str:
        match self:
            case Null: return "null"
            case Bool(_): return "bool"
            case Int(_): return "int"
            case Float(_): return "float"
            case Str(_): return "string"
            case List(_): return "array"
            case Obj(_): return "object"
            case Bytes(_): return "bytes"

    def is_null(self) -> bool:
        match self:
            case Null: return True
            case _: return False
    def as_bool(self) -> bool:
        match self:
            case Bool(b): return b
            case _: raise self._wrong("a bool")
    def as_int(self) -> int:
        match self:
            case Int(n): return n
            case _: raise self._wrong("an int")
    # Accepts an int as well.
    def as_float(self) -> float:
        match self:
            case Float(x): return x
            case Int(n): return float(n)
            case _: raise self._wrong("a float")
    def as_str(self) -> str:
        match self:
            case Str(s): return s
            case _: raise self._wrong("a string")
    # The array itself, not a copy: changes to the list show up in this value.
    def as_list(self) -> list[Value]:
        match self:
            case List(xs): return xs
            case _: raise self._wrong("an array")
    # The object itself, not a copy.
    def as_obj(self) -> dict[str, Value]:
        match self:
            case Obj(d): return d
            case _: raise self._wrong("an object")
    def as_bytes(self) -> list[u8]:
        match self:
            case Bytes(b): return b
            case _: raise self._wrong("bytes")
    # Where a value may be missing, null is None: `port: int? = doc["port"]`
    def _maybe_bool(self) -> bool?: return None if self.is_null() else self.as_bool()
    def _maybe_int(self) -> int?: return None if self.is_null() else self.as_int()
    def _maybe_float(self) -> float?: return None if self.is_null() else self.as_float()
    def _maybe_str(self) -> str?: return None if self.is_null() else self.as_str()
    # For the methods of str and list, which the compiler calls on the value inside: v["name"].upper(), v["tags"].append("x")
    def _text(self, method: str) -> str:
        match self:
            case Str(s): return s
            case Bytes(_): raise TypeError(f"this value is bytes: write .decode().{method}(...)")
            case _: raise self._lacks(method)
    def _items(self, method: str) -> list[Value]:
        match self:
            case List(xs): return xs
            case _: raise self._lacks(method)
    def _lacks(self, method: str) -> AttributeError: return AttributeError(f"'{self._type_name()}' object has no attribute '{method}'")
    # The name that type() of Python gives the value (one place for it: whoever adds a case has to name it here)
    def _type_name(self) -> str:
        match self:
            case Null: return "NoneType"
            case Bool(_): return "bool"
            case Int(_): return "int"
            case Float(_): return "float"
            case Str(_): return "str"
            case List(_): return "list"
            case Obj(_): return "dict"
            case Bytes(_): return "bytes"
    # "%d" % value, "%.2f" % value and "%c" % value
    def _as_whole(self) -> int:
        match self:
            case Int(n): return n
            case Bool(b): return int(b)
            case Float(x): return int(x)
            case _: raise TypeError(f"%d format: a real number is required, not {self._type_name()}")
    def _as_real(self) -> float:
        match self:
            case Int(n): return float(n)
            case Bool(b): return float(int(b))
            case Float(x): return x
            case _: raise TypeError(f"must be real number, not {self._type_name()}")
    def _as_char(self) -> str:
        match self:
            case Int(n): return chr(n)
            case Str(s):
                if len(s) == 1: return s
                raise TypeError("%c requires int or char")
            case _: raise TypeError("%c requires int or char")
    # sys.exit(value)
    def _exit_parts(self) -> (str, int, int):
        match self:
            case Null: return ("None", 0, 0)
            case Int(n): return (str(n), n, 1)
            case Bool(b): return (str(b), int(b), 2)
            case Str(s): return (s, 1, 3)
            case Float(x): return (str(x), 1, 4)
            case _: return (str(self), 1, 5)
    def decode(self, encoding: str = "utf-8", errors: str = "strict") -> str:
        match self:
            case Bytes(b): return b.decode(encoding, errors)
            case _: raise self._lacks("decode")
    def _wrong(self, want: str) -> TypeError: return TypeError(f"expected {want}, but this JSON value is {_a(self.kind())}: {self._short()}")
    def _short(self) -> str:
        match self:
            case List(xs): return f"[{len(xs)} items]"
            case Obj(d): return f"{{{len(d)} keys}}"
            case Bytes(b): return f"b'...' of {len(b)} bytes"
            case _:
                s = dumps(self, ensure_ascii=False)
                return s if len(s) <= 40 else s[:37] + "..."

    # v["key"] on an object, v[index] and v[a:b] on an array, a text or bytes
    def __getitem__(self, key) -> Value:
        if isinstance(key, str): return self.as_obj()[key]
        elif isinstance(key, Value):
            match key:
                case Str(k): return self.as_obj()[k]
                case _: pass
            match self:
                case Obj(d): raise key._no_key(d)
                case _: return self[key.as_int()]
        elif isinstance(key, slice):
            a, step, n = key._places(len(self))
            match self:
                case List(xs): return Value.List(xs[a:a + n] if step == 1 else [xs[a + k * step] for k in range(n)])
                case Str(s): return Value.Str(s[a:a + n] if step == 1 else "".join([s[a + k * step] for k in range(n)]))
                case Bytes(b): return Value.Bytes(b[a:a + n] if step == 1 else [b[a + k * step] for k in range(n)])
                case _: raise self._wrong("an array")
        elif isinstance(key, tuple):
            match self:
                case Obj(d): raise _missing(key, d)
                case _: raise TypeError(f"{self._type_name()} indices must be integers or slices, not tuple")
        else:
            match self:
                case Str(s): return Value.Str(s[key])
                case Bytes(b): return Value.Int(int(b[key]))
                case Obj(d): raise _missing(key, d)
                case _: return self.as_list()[key]
    # v["key"] = x and v[index] = x, for anything that of() accepts
    def __setitem__(self, key, x):
        if isinstance(key, str): self.as_obj()[key] = of(x)
        elif isinstance(key, Value):
            match key:
                case Str(k): self.as_obj()[k] = of(x)
                case _: self.as_list()[key.as_int()] = of(x)
        else: self.as_list()[key] = of(x)
    def __delitem__(self, key):
        if isinstance(key, str): del self.as_obj()[key]
        elif isinstance(key, Value):
            match key:
                case Str(k):
                    del self.as_obj()[k]
                    return
                case _: pass
            match self:
                case Obj(d): raise key._no_key(d)
                case _: del self.as_list()[key.as_int()]
        elif isinstance(key, slice): del self.as_list()[key]
        else:
            match self:
                case Obj(d): raise _missing(key, d)
                case _: del self.as_list()[key]
    # What Python says about this value as a key that is not a text: an object has no such key, and a list has no hash.
    # Only a document that the program wrote itself, {1: "a", "b": 2}, can have had a number for a key. It is a text there, too, and to say that it is missing would be wrong. In a
    # program that has written none, every key was a text from the beginning.
    def _no_key(self, d: dict[str, Value]) -> KeyError:
        match self:
            case List(_) | Obj(_): raise TypeError(f"unhashable type: '{self._type_name()}'")
            case Int(_) | Float(_) | Bool(_) | Null:
                for text in self._as_keys() if cys_json_has_keyed() else []:
                    if text in d: raise TypeError(f"the keys of a document are texts: ask for {text!r}, not for the value {self}")
            case _: pass
        return KeyError(self)
    # The texts of all keys that Python takes for the same one: 1, 1.0 and True are
    def _as_keys(self) -> list[str]:
        match self:
            case Bool(b): return _equal_keys(1.0 if b else 0.0)
            case Int(n): return [str(n)] + (_equal_keys(float(n)) if -9007199254740992 <= n <= 9007199254740992 else [])
            case Float(x): return _equal_keys(x)
            case Null: return ["null"]
            case _: return [str(self)]
    # The value under a key, or None when it is missing or this is not an object:
    #     port = cfg.get("port")?.as_int() ?? 8080
    def get(self, key, default=_Missing()):
        if isinstance(default, _Missing): return self._find(key)
        else:
            match self:
                case Obj(_): return self._find(key) ?? of(default)
                case _: raise self._wrong("an object")
    def _find(self, key) -> Value?:
        match self:
            case Obj(d):
                if isinstance(key, str): return d.get(key)
                else:
                    if isinstance(key, Value):
                        match key:
                            case Str(k): return d.get(k)
                            case _: pass
                    _missing(key, d)
                    return None
            case _: return None
    # A key of an object, or an element of an array
    def __contains__(self, x) -> bool:
        match self:
            case Obj(d):
                if isinstance(x, str): return x in d
                elif isinstance(x, Value):
                    match self._find(x):
                        case None: return False
                        case _: return True     # null is there, too
                else:
                    _missing(x, d)
                    return False
            case List(xs): return of(x) in xs
            case Str(s): return of(x).as_str() in s
            case Bytes(b):
                match of(x):
                    case Bytes(c): return b.find(c) >= 0
                    case Int(n): return any(int(e) == n for e in b)
                    case _: raise of(x)._wrong("bytes")
            case _: raise TypeError(f"argument of type '{self._type_name()}' is not a container or iterable")
    def __len__(self) -> int:
        match self:
            case List(xs): return len(xs)
            case Obj(d): return len(d)
            case Str(s): return len(s)
            case Bytes(b): return len(b)
            case _: raise TypeError(f"object of type '{self._type_name()}' has no len()")
    def __bool__(self) -> bool:
        match self:
            case Null: return False
            case Bool(b): return b
            case Int(n): return n != 0
            case Float(x): return x != 0.0
            case _: return len(self) > 0
    # The elements of an array, or the keys of an object as Value.Str; see also items().
    def __iter__(self) -> Iterator[Value]:
        match self:
            case List(xs):
                for x in xs: yield x
            case Obj(d):
                for k in d: yield Value.Str(k)
            case Str(s):
                for c in s: yield Value.Str(c)
            case Bytes(b):
                for c in b: yield Value.Int(int(c))
            case _: raise TypeError(f"'{self._type_name()}' object is not iterable")
    # The methods of lists and dicts that are not left to the compiler
    def copy(self) -> Value:
        match self:
            case List(xs): return Value.List(xs.copy())
            case Obj(d): return Value.Obj(d.copy())
            case _: raise self._lacks("copy")
    # copy.copy(): what cannot be changed is its own copy
    def __copy__(self) -> Value:
        match self:
            case List(_) | Obj(_): return self.copy()
            case Bytes(b): return Value.Bytes(b.copy())
            case _: return self
    def clear(self):
        match self:
            case List(xs): xs.clear()
            case Obj(d): d.clear()
            case _: raise self._lacks("clear")
    def pop(self, key=_Missing(), default=_Missing()) -> Value:
        match self:
            case List(xs):
                if isinstance(key, _Missing): return xs.pop()
                else: return xs.pop(of(key).as_int())
            case Obj(d):
                if isinstance(key, _Missing): raise TypeError("pop expected at least 1 argument, got 0")
                else:
                    if isinstance(key, tuple): pass
                    else:
                        match of(key):
                            case Str(s):
                                if s in d: return d.pop(s)
                            case _:
                                if len(d) > 0: _missing(key, d)     # Python does not ask an empty dict for the hash
                    if isinstance(default, _Missing):
                        if isinstance(key, tuple): raise KeyError(key)
                        else: raise KeyError(of(key))
                    else: return of(default)
            case _: raise self._lacks("pop")
    def update(self, o):
        match self:
            case Obj(d):
                for k, x in of(o).items(): d[k] = x
            case _: raise self._lacks("update")
    def setdefault(self, key: str, default=None) -> Value:
        match self:
            case Obj(d): return d.setdefault(key, of(default))
            case _: raise self._lacks("setdefault")
    def append(self, x): self._items("append").append(of(x))
    def extend(self, more):
        xs = self._items("extend")
        for x in [e for e in of(more)]: xs.append(x)    # (it may be the same list)
    def insert(self, index: int, x): self._items("insert").insert(index, of(x))
    def remove(self, x): self._items("remove").remove(of(x))
    def reverse(self): self._items("reverse").reverse()
    def sort(self, key=None, reverse: bool = False):
        if key is None: self._items("sort").sort(reverse=reverse)
        else: self._items("sort").sort(key=key, reverse=reverse)
    # v += [1] changes the list itself, which others may hold, too
    def __iadd__(self, o) -> Value:
        match self:
            case List(xs):
                for x in [e for e in of(o)]: xs.append(x)
                return self
            case _: return self + o
    def index(self, x) -> int:
        match self:
            case List(xs): return xs.index(of(x))
            case Str(s): return s.index(of(x).as_str())
            case _: raise self._lacks("index")
    def count(self, x) -> int:
        match self:
            case List(xs): return xs.count(of(x))
            case Str(s): return s.count(of(x).as_str())
            case _: raise self._lacks("count")
    # For "..." % value and "...".format(value) with a format that is known at run time only (_percent and _fmt_value of the prelude)
    def _format_kind(self) -> int:
        match self:
            case Bool(_): return 1
            case Int(_): return 2
            case Float(_): return 3
            case _: return 0
    def _format_int(self) -> int:
        match self:
            case Bool(b): return 1 if b else 0
            case Int(n): return n
            case _: return 0
    def _format_float(self) -> float:
        match self:
            case Float(x): return x
            case _: return 0.0
    def _format_names(self) -> list[str]:
        match self:
            case Obj(d): return list(d.keys())
            case _: return []
    def _format_values(self) -> list[Value]:
        match self:
            case Obj(d): return list(d.values())
            case _: return []
    # 2: names in brackets take values from it, 1: it has [], 0: neither
    def _format_mapping(self) -> int:
        match self:
            case Obj(_): return 2
            case List(_): return 1
            case Bytes(_): return 1
            case _: return 0
    def keys(self) -> list[str]: return self.as_obj().keys()
    def values(self) -> list[Value]: return self.as_obj().values()
    def items(self) -> list[(str, Value)]: return self.as_obj().items()

    # Calculations and comparisons work as they do on the plain values: v["n"] + 1, v["name"] == "Ali", v["price"] > 9.5
    def __add__(self, o) -> Value: return _calc(self, of(o), "+")
    def __radd__(self, o) -> Value: return _calc(of(o), self, "+")
    def __sub__(self, o) -> Value: return _calc(self, of(o), "-")
    def __rsub__(self, o) -> Value: return _calc(of(o), self, "-")
    def __mul__(self, o) -> Value: return _calc(self, of(o), "*")
    def __rmul__(self, o) -> Value: return _calc(of(o), self, "*")
    def __truediv__(self, o) -> Value: return _calc(self, of(o), "/")
    def __rtruediv__(self, o) -> Value: return _calc(of(o), self, "/")
    def __floordiv__(self, o) -> Value: return _calc(self, of(o), "//")
    def __rfloordiv__(self, o) -> Value: return _calc(of(o), self, "//")
    def __mod__(self, o) -> Value: return _calc(self, of(o), "%")
    def __rmod__(self, o) -> Value: return _calc(of(o), self, "%")
    def __pow__(self, o) -> Value: return _calc(self, of(o), "**")
    def __rpow__(self, o) -> Value: return _calc(of(o), self, "**")
    def __abs__(self) -> Value:
        match self:
            case Int(n): return Value.Int(abs(n))
            case Float(x): return Value.Float(abs(x))
            case Bool(b): return Value.Int(int(b))
            case _: raise TypeError(f"bad operand type for abs(): '{self._type_name()}'")
    def __neg__(self) -> Value:
        match self:
            case Float(x): return Value.Float(-x)
            case _: return _calc(Value.Int(0), self, "-")
    def __int__(self) -> int:
        match self:
            case Str(s): return int(s)
            case Float(x): return int(x)
            case Bool(b): return int(b)
            case _: return self.as_int()
    def __float__(self) -> float:
        match self:
            case Str(s): return float(s)
            case Bool(b): return float(b)
            case _: return self.as_float()
    def __lt__(self, o) -> bool: return _ordered(self, of(o), 0)
    def __gt__(self, o) -> bool: return _ordered(self, of(o), 1)
    def __le__(self, o) -> bool: return _ordered(self, of(o), 2)
    def __ge__(self, o) -> bool: return _ordered(self, of(o), 3)

    # Structural; 1 == 1.0 as in Python
    def __eq__(self, o) -> bool: return self._same(of(o))
    def _same(self, o: Value) -> bool:
        match self:
            case Null: return o.is_null()
            case Bool(a):
                match o:
                    case Bool(b): return a == b
                    case Int(b): return int(a) == b
                    case Float(b): return float(a) == b
                    case _: return False
            case Int(a):
                match o:
                    case Int(b): return a == b
                    case Float(b): return a == b
                    case Bool(b): return a == int(b)
                    case _: return False
            case Float(a):
                match o:
                    case Float(b): return a == b
                    case Int(b): return a == b
                    case Bool(b): return a == float(b)
                    case _: return False
            case Str(a):
                match o:
                    case Str(b): return a == b
                    case _: return False
            case List(a):
                cyb_deep()
                match o:
                    case List(b): return a == b
                    case _: return False
            case Obj(a):
                cyb_deep()
                match o:
                    case Obj(b): return a == b
                    case _: return False
            case Bytes(a):
                match o:
                    case Bytes(b): return a == b
                    case _: return False
    # As print() shows the same data in Python; json.dumps(v) gives JSON.
    def __str__(self) -> str:
        match self:
            case Str(s): return s
            case _: return repr(self)
    # f"{v:05d}": the format is that of the value inside
    def __format__(self, spec: str) -> str:
        if not spec: return str(self)
        match self:
            case Int(n): return format(n, spec)
            case Float(x): return format(x, spec)
            case Bool(b): return format(b, spec)
            case Str(s): return format(s, spec)
            case _: raise TypeError(f"unsupported format string passed to {self._type_name()}.__format__")
    def __repr__(self) -> str:
        match self:
            case Null: return "None"
            case Bool(b): return repr(b)
            case Int(n): return repr(n)
            case Float(x): return repr(x)
            case Str(s): return repr(s)
            case List(xs): return repr(xs) if cyb_show_level() < 32 else _shown(self)
            case Obj(d): return repr(d) if cyb_show_level() < 32 else _shown(self)
            case Bytes(b): return repr(b)

# The text of what is nested deeply. repr() makes a text of each container, which is copied as often as there are others around it: from here on there is only one.
@noinline
def _shown(v: Value) -> str:
    out: list[u8] = []
    _show(v, out)
    return out.decode()
def _show(v: Value, out: list[u8]):
    match v:
        case List(xs):
            if not cyb_show_list(xs):
                out += b"[...]"
                return
            out.append(91)
            k = 0
            for x in xs:
                if k > 0: out += b", "
                k = 1
                _show(x, out)
            out.append(93)
            cyb_show_end()
        case Obj(d):
            if not cyb_show_dict(d):
                out += b"{...}"
                return
            out.append(123)
            k = 0
            for name, x in d.items():
                if k > 0: out += b", "
                k = 1
                out += repr(name).encode()
                out += b": "
                _show(x, out)
            out.append(125)
            cyb_show_end()
        case _: out += repr(v).encode()

struct _Missing: pass

def _counted(v: Value) -> Value:
    match v:
        case Bool(b): return Value.Int(int(b))
        case _: return v
def _calc(a: Value, b: Value, op: str) -> Value:
    match a:
        case Str(s):
            match b:
                case Str(t):
                    if op == "+": return Value.Str(s + t)
                case Int(n):
                    if op == "*": return Value.Str(s * n)
                case _: pass
        case List(xs):
            match b:
                case List(ys):
                    if op == "+": return Value.List(xs + ys)
                case Int(n):
                    if op == "*": return Value.List(xs * n)
                case _: pass
        case Bytes(c):
            match b:
                case Bytes(d):
                    if op == "+": return Value.Bytes(c + d)
                case Int(n):
                    if op == "*": return Value.Bytes(c * n)
                case _: pass
        case Int(n):
            match b:
                case Int(m):
                    if op == "+": return Value.Int(n + m)
                    elif op == "-": return Value.Int(n - m)
                    elif op == "*": return Value.Int(n * m)
                    elif op == "//": return Value.Int(n // m)
                    elif op == "%": return Value.Int(n % m)
                    elif op == "**" and m >= 0: return Value.Int(n ** m)
                    elif op == "**": return Value.Float(float(n) ** m)
                    else: return Value.Float(n / m)
                case Str(t):
                    if op == "*": return Value.Str(t * n)
                case List(ys):
                    if op == "*": return Value.List(ys * n)
                case Bytes(d):
                    if op == "*": return Value.Bytes(d * n)
                case _: pass
        case _: pass
    numbers, sized = ["int", "float", "bool"], ["str", "list", "bytes"]
    p, q = a._type_name(), b._type_name()
    # True counts as 1; the other side is a number, or a text that is repeated
    if (p == "bool" or q == "bool") and (p in numbers and q in numbers or op == "*" and (p in sized or q in sized)): return _calc(_counted(a), _counted(b), op)
    if p not in numbers or q not in numbers:
        if op == "+" and p in ["str", "list"]: raise TypeError(f"can only concatenate {p} (not \"{q}\") to {p}")
        if op == "+" and p == "bytes": raise TypeError(f"can't concat {q} to bytes")
        if op == "*" and (p in sized or q in sized): raise TypeError(f"can't multiply sequence by non-int of type '{q if p in sized else p}'")
        name = "** or pow()" if op == "**" else op
        raise TypeError(f"unsupported operand type(s) for {name}: '{p}' and '{q}'")
    x, y = a.as_float(), b.as_float()
    return Value.Float(x + y if op == "+" else x - y if op == "-" else x * y if op == "*" else x / y if op == "/" else x // y if op == "//" else x ** y if op == "**" else x % y)

# The operators < > <= >= have the numbers 0 to 3
def _by(x, y, op: int) -> bool: return x < y if op == 0 else x > y if op == 1 else x <= y if op == 2 else x >= y
def _ordered(a: Value, b: Value, op: int) -> bool:
    match a:
        case Str(s):
            match b:
                case Str(t): return _by(s, t, op)
                case _: pass
        case Int(n):
            match b:
                case Int(m): return _by(n, m, op)
                case Float(m): return _by(n, m, op)
                case _: pass
        case Float(n):
            match b:
                case Int(m): return _by(n, m, op)
                case _: pass
        case Bytes(c):
            match b:
                case Bytes(d): return _by(c, d, op)
                case _: pass
        case List(xs):
            match b:
                case List(ys):
                    cyb_deep()
                    # the first elements that are not equal decide
                    for i in range(min(len(xs), len(ys))):
                        if not xs[i]._same(ys[i]): return _ordered(xs[i], ys[i], op)
                    return _by(len(xs), len(ys), op)
                case _: pass
        case _: pass
    numbers = ["int", "float", "bool"]
    if a.kind() not in numbers or b.kind() not in numbers:
        sign = ["<", ">", "<=", ">="][op]
        raise TypeError(f"'{sign}' not supported between instances of '{a._type_name()}' and '{b._type_name()}'")
    return _by(float(a), float(b), op)

# What the compiler makes of a literal with values of different types
def _dict(d: dict[str, Value]) -> Value: return Value.Obj(d)
def _list(v: list[Value]) -> Value: return Value.List(v)
def _null(_: int) -> Value: return Value.Null
# The attribute `code` of a SystemExit, from its fields
def _exit_code(kind: int, status: int, text: str) -> Value:
    if kind == 0: return Value.Null if status == 0 else Value.Int(status)
    if kind == 1: return Value.Int(status)
    if kind == 2: return Value.Bool(status != 0)
    if kind == 3: return Value.Str(text)
    if kind == 4: return Value.Float(float(text))
    raise TypeError(f"the code of this SystemExit is neither a number nor a text: {text}")

def _a(kind: str) -> str:
    if kind == "null": return "null"
    return ("an " if kind[0] in "aio" else "a ") + kind

# A Value made from Cypra data
def of(x) -> Value: return Value.Null if x is None else _of(x)
def _of(x) -> Value:
    if isinstance(x, Value): return x
    elif isinstance(x, bool): return Value.Bool(x)
    elif isinstance(x, (int, i8, i16, i32, u8, u16, u32)): return Value.Int(x)
    elif isinstance(x, (float, f32)): return Value.Float(x)
    elif isinstance(x, str): return Value.Str(x)
    elif isinstance(x, list[u8]): return Value.Bytes(x)
    elif isinstance(x, (list, tuple)): return Value.List([of(e) for e in x])
    elif isinstance(x, (dict, _Counter, _defaultdict, _OrderedDict)): return Value.Obj({_kept_key(k): of(e) for k, e in x.items()})
    else: return x.to_json()
# The same with the fields of objects as dicts, for dataclasses.asdict() and vars()
def _deep(x) -> Value: return Value.Null if x is None else _deep_of(x)
def _deep_of(x) -> Value:
    if isinstance(x, Value): return x
    elif isinstance(x, (bool, int, i8, i16, i32, u8, u16, u32, float, f32, str, list[u8])): return _of(x)
    elif isinstance(x, (list, tuple, set)): return Value.List([_deep(e) for e in x])
    elif isinstance(x, (dict, _Counter, _defaultdict, _OrderedDict)): return Value.Obj({_kept_key(k): _deep(e) for k, e in x.items()})
    elif hasattr(x, "to_json"): return x.to_json()
    elif hasattr(x, "isoformat"): return Value.Str(str(x))
    else: return _of(__asdict(x))
def _equal_keys(x: float) -> list[str]:
    r = [_key(x)]
    if abs(x) < 1e18 and x == float(int(x)): r.append(str(int(x)))
    if x == 0.0: r += ["false", "0.0", "-0.0"]
    if x == 1.0: r.append("true")
    return r
# The error for a key that is no text, or that is not there
def _missing(key, d: dict[str, Value]) -> KeyError:
    if isinstance(key, tuple): return KeyError(key)
    else: return of(key)._no_key(d)
# A key of a document that stays in the program, other than one that dumps() writes
def _kept_key(k) -> str:
    if isinstance(k, str): return k
    else:
        cys_json_keyed()
        return _key(k)
# Numbers, bools and None as keys become text, as in Python
def _key(k) -> str:
    if k is None: return "null"
    else: return _key_of(k)
def _key_of(k) -> str:
    if isinstance(k, str): return k
    elif isinstance(k, bool): return "true" if k else "false"
    elif isinstance(k, (float, f32)): return "NaN" if k != k else "Infinity" if k == float("inf") else "-Infinity" if k == float("-inf") else str(k)
    elif isinstance(k, tuple): raise TypeError("keys must be str, int, float, bool or None, not tuple")
    elif hasattr(k, "_is_plain"): return _key(k.value)      # a member of an enum that is a number or a text itself
    elif hasattr(k, "_is_member"): raise TypeError(f"keys must be str, int, float, bool or None, not {type(k)}")
    else: return str(k)

# ---------------------------------------------------------------- parsing

# The bytes of a text have a 0 at the end, so that none of these loops has to look for it.

# The first byte from d[i] on that ends or interrupts a string: a quote, a backslash or a control character
def _plain(d: list[u8], i: int) -> int:
    while d[i] >= 32 and d[i] != 34 and d[i] != 92: i += 1
    return i
# Behind white space
def _skip(d: list[u8], i: int) -> int:
    while d[i] in b" \n\r\t": i += 1
    return i
def _digits(d: list[u8], i: int) -> int:
    while 48 <= d[i] <= 57: i += 1
    return i

_TENS = [1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22]
enum _Kind: Nothing, Integer, Float, Large      # Large: an integer that does not fit into 64 bits, as the nearest float
struct _Number:
    kind: _Kind
    end: int            # the place behind it
    n: int = 0
    x: float = 0.0

# The number at d[start], which is a digit or "-"
def _number(d: list[u8], start: int) -> _Number:
    i = start
    minus = d[i] == 45
    if minus: i += 1
    first = i
    m: u64 = 0          # all digits as one integer, right for up to 19 of them
    if d[i] == 48: i += 1
    else:
        while 48 <= d[i] <= 57:
            m = m *% 10 +% u64(d[i] - 48)
            i += 1
        if i == first: return _Number(_Kind.Nothing, start)
    whole = i
    digits = i - first
    exponent = 0
    if d[i] == 46 and 48 <= d[i + 1] <= 57:
        i += 1
        while 48 <= d[i] <= 57:
            m = m *% 10 +% u64(d[i] - 48)
            i += 1
        exponent = whole + 1 - i
        digits = i - first
    if d[i] in b"eE":
        j = i + 1
        down = d[j] == 45
        if d[j] in b"+-": j += 1
        if 48 <= d[j] <= 57:
            e = 0
            while 48 <= d[j] <= 57:
                if e < 100000: e = e * 10 + int(d[j]) - 48
                j += 1
            exponent += -e if down else e
            i = j
    if i == whole:
        if digits < 19 or digits == 19 and m <= 9223372036854775807: return _Number(_Kind.Integer, i, -int(m) if minus else int(m))
        if digits == 19 and minus and m == 9223372036854775808: return _Number(_Kind.Integer, i, -9223372036854775807 - 1)
    x = 0.0
    if -22 <= exponent <= 0 and digits <= 15: x = float(int(m)) / _TENS[-exponent]         # both numbers are exact, so the one rounding is right
    elif digits <= 19: x = float(f"{m}e{exponent}")
    else: x = float(d[first:i])
    return _Number(_Kind.Large if i == whole else _Kind.Float, i, 0, -x if minus else x)

# The value of a text, or of bytes in UTF-8. With a type that the program expects, the compiler calls _loads_as instead.
def loads(text) -> Value:
    p = _parser(text)
    return p.parse(True)
def load(f) -> Value: return loads(f.read())

def _parser(text) -> _Parser:
    if isinstance(text, str):
        if text.startswith("\ufeff"): raise _bytes_parser(text.encode()).fail("Unexpected UTF-8 BOM (decode using utf-8-sig)", 0)
        return _bytes_parser(text.encode())
    else:
        # Python skips the mark in bytes; decode() finds out whether they are UTF-8
        return _bytes_parser(text.decode().removeprefix("\ufeff").encode())
def _bytes_parser(d: list[u8]) -> _Parser:
    d.append(0)             # a stop byte, so that no loop has to look for the end
    return _Parser(d, [], [])

# ---- a document that is only read
#     doc = json.parse(text)
#     for p in doc["points"]: total += p["x"].as_float()
# parse() makes no dicts and no texts: it goes over the text once, checks it, and notes where every value stands. A number or a text is made when
# it is asked for. That takes a third of the time and memory of loads(), for data that is looked at once. Where a name stands twice in an object,
# the first one counts (loads(): the last one). node.value() makes the Value that loads() would have given.
_OBJ = 1
_ARR = 2
_STR = 3
_ESC = 4            # a text with a backslash in it
_NUM = 5
_TRUE = 6
_FALSE = 7
_NULL = 8
_WORD = 9           # NaN, Infinity, -Infinity

# A document is a list of numbers in the order of the text: for every value and every name where it begins << 4 | what it is. Behind an object or an
# array stands one more: the place behind its last member | the number of its members << 32. A name stands in front of its value.
class _Document:
    d: list[u8]             # the bytes of the text, then 16 zeros
    cells: list[u64]
    # The cell behind the value at cell i
    @inline
    def _behind(self, i: int) -> int: return int(self.cells[i + 1] & 0xFFFFFFFF) if self.cells[i] & 15 <= 2 else i + 1

struct Node:
    _doc: _Document
    _at: int

    @inline
    def _kind(self) -> int: return int(self._doc.cells[self._at] & 15)
    @inline
    def _place(self) -> int: return int(self._doc.cells[self._at] >> 4)
    # "null", "bool", "int", "float", "string", "array" or "object"
    def kind(self) -> str:
        k = self._kind()
        if k == _NUM: return "int" if _number(self._doc.d, self._place()).kind == _Kind.Integer else "float"
        return ("", "object", "array", "string", "string", "", "bool", "bool", "null", "float")[k]
    def is_null(self) -> bool: return self._kind() == _NULL
    # The same as from loads()
    def value(self) -> Value:
        # its part of the text, up to the next value: the document itself may be read by other threads at this moment
        d = self._doc.d
        cells = self._doc.cells
        k = self._doc._behind(self._at)
        part = d[self._place() - (1 if self._kind() in (_STR, _ESC) else 0):int(cells[k] >> 4) if k < len(cells) else len(d)]
        for _ in range(16): part.append(0)
        return _Parser(part, [], []).parse(False)
    def _wrong(self, want: str) -> TypeError: return self.value()._wrong(want)

    def as_float(self) -> float:
        x = self._doc.cells[self._at]
        return _real_at(self._doc.d, int(x >> 4)) if x & 15 == 5 else self.value().as_float()
    def as_int(self) -> int:
        x = self._doc.cells[self._at]
        if x & 15 == 5:
            r = _number(self._doc.d, int(x >> 4))
            if r.kind == _Kind.Integer: return r.n
        return self.value().as_int()
    def as_bool(self) -> bool:
        k = self._kind()
        return k == _TRUE if k == _TRUE or k == _FALSE else self.value().as_bool()
    def as_str(self) -> str:
        x = self._doc.cells[self._at]
        if x & 15 != 3: return self.value().as_str()
        d = self._doc.d
        i = int(x >> 4)
        return d[i:_text_end(d, i)].decode()

    # The cell of the member with this name, or -1
    def _find(self, key: str) -> int:
        cells = self._doc.cells
        d = self._doc.d
        i = self._at + 2
        end = int(cells[self._at + 1] & 0xFFFFFFFF)
        # a name of kind 3 has no quote in it; a key with one would be found in the text behind the name
        want = cyb_key(key)
        if want != 0:                           # up to seven bytes: they and the quote behind them are compared at once
            mask = cyb_key_mask(key)
            while i < end:
                name = cells[i]
                i += 1
                if name & 15 == 3:
                    if _word_at(d, int(name >> 4)) & mask == want and '"' not in key: return i
                elif Node(self._doc, i - 1).as_str() == key: return i
                i = int(cells[i + 1] & 0xFFFFFFFF) if cells[i] & 15 <= 2 else i + 1
            return -1
        k = key.encode()
        n = len(k)
        while i < end:
            name = cells[i]
            p = int(name >> 4)
            i += 1
            if name & 15 == 3 and p + n < len(d) and d[p + n] == 34 and d[p:p + n] == k and '"' not in key: return i
            if name & 15 == 4 and Node(self._doc, i - 1).as_str() == key: return i
            i = int(cells[i + 1] & 0xFFFFFFFF) if cells[i] & 15 <= 2 else i + 1
        return -1
    def __getitem__(self, key) -> Node:
        if isinstance(key, str):
            if self._kind() != _OBJ: raise self._wrong("an object")
            i = self._find(key)
            if i < 0: raise KeyError(key)
            return Node(self._doc, i)
        else:
            if self._kind() != _ARR: raise self._wrong("an array")
            n = len(self)
            k = key + n if key < 0 else key
            if k < 0 or k >= n: raise IndexError("list index out of range")
            i = self._at + 2
            for _ in range(k): i = self._doc._behind(i)
            return Node(self._doc, i)
    def get(self, key: str) -> Node?:
        if self._kind() != _OBJ: raise self._wrong("an object")
        i = self._find(key)
        return Node(self._doc, i) if i >= 0 else None
    def __contains__(self, key: str) -> bool: return self.get(key) is not None
    def __len__(self) -> int:
        if self._kind() > _ARR: raise self._wrong("an array or an object")
        return int(self._doc.cells[self._at + 1] >> 32)
    # As for a Value: 0, null, false and what is empty count as false
    def __bool__(self) -> bool: return len(self) > 0 if self._kind() <= _ARR else bool(self.value())
    # The elements of an array
    def __iter__(self) -> Iterator[Node]:
        if self._kind() != _ARR: raise self._wrong("an array")
        i = self._at + 2
        end = int(self._doc.cells[self._at + 1] & 0xFFFFFFFF)
        while i < end:
            yield Node(self._doc, i)
            i = self._doc._behind(i)
    # The members of an object
    def items(self) -> Iterator[(str, Node)]:
        if self._kind() != _OBJ: raise self._wrong("an object")
        i = self._at + 2
        end = int(self._doc.cells[self._at + 1] & 0xFFFFFFFF)
        while i < end:
            yield (Node(self._doc, i).as_str(), Node(self._doc, i + 1))
            i = self._doc._behind(i + 1)
    def __str__(self) -> str: return str(self.value())
    def __repr__(self) -> str: return repr(self.value())

def parse(text) -> Node:
    d = _bytes_of(text)
    cells = _scan(d)
    if not cells:
        loads(text)                             # says what is wrong, and where
        raise JSONDecodeError("Expecting value: line 1 column 1 (char 0)", msg="Expecting value", doc=str(text), pos=0, lineno=1, colno=1)
    return Node(_Document(d, cells), 0)
# The bytes of the text and 16 zeros, so that eight bytes can be read at every place of the text
def _bytes_of(text) -> list[u8]:
    d: list[u8] = []
    if isinstance(text, str):
        d.reserve(len(text) + 16)
        d += text.encode()
    else: d += text.decode().removeprefix("\ufeff").encode()
    for _ in range(16): d.append(0)
    return d

# Eight bytes at once. The answers have the highest bit set in the bytes that were looked for; only the first one of them is certain.
_ONE: u64 = 0x0101010101010101
_HIGH: u64 = 0x8080808080808080
# What ends a text or interrupts it: a quote, a backslash or a control character
@inline
def _stops(w: u64) -> u64:
    q = w ^ 0x2222222222222222
    b = w ^ 0x5C5C5C5C5C5C5C5C
    return ((q -% 0x0101010101010101) & ~q | (b -% 0x0101010101010101) & ~b | (w -% 0x2020202020202020) & ~w) & 0x8080808080808080
# What is no digit
@inline
def _strange(w: u64) -> u64:
    t = w ^ 0x3030303030303030
    return (t +% 0x7676767676767676 | t) & 0x8080808080808080
# The first byte at or behind i that _plain() would stop at. d has 16 zeros behind the text.
@inline
def _text_end(d: list[u8], i: int) -> int:
    while True:
        s = _stops(_word_at(d, i))
        if s: return i + (_lowest(s) >> 3)
        i += 8
@inline
def _digits_end(d: list[u8], i: int) -> int:
    while True:
        s = _strange(_word_at(d, i))
        if s: return i + (_lowest(s) >> 3)
        i += 8
# The number that eight digits make
@inline
def _eight(w: u64) -> u64:
    x = (w & 0x0F0F0F0F0F0F0F0F) *% 2561 >> 8
    x = (x & 0x00FF00FF00FF00FF) *% 6553601 >> 16
    return (x & 0x0000FFFF0000FFFF) *% 42949672960001 >> 32
# The float at d[i], which scan() has checked. Up to 15 digits without an exponent need one division of two exact numbers.
def _real_at(d: list[u8], i: int) -> float:
    j = i + 1 if d[i] == 45 else i
    w = _word_at(d, j)
    s = _strange(w)
    if s:
        n = _lowest(s) >> 3
        m = _eight(w << u64(64 - 8 * n))
        j += n
        down = 0
        point = d[j] == 46
        if point:
            w = _word_at(d, j + 1)
            s = _strange(w)
            down = _lowest(s) >> 3 if s else 8
            m = m * _WHOLE_TENS[down] + _eight(w << u64(64 - 8 * down))
            j += 1 + down
            if not s:
                w = _word_at(d, j)
                s = _strange(w)
                more = _lowest(s) >> 3 if s else 8
                if more:
                    if n + down + more <= 15: m = m * _WHOLE_TENS[more] + _eight(w << u64(64 - 8 * more))
                    down += more
                    j += more
        if s and n + down <= 15 and d[j] | 32 != 101:
            x = float(int(m)) / _TENS[down]
            return -x if d[i] == 45 and (point or x != 0.0) else x      # -0 is a whole number, which has no sign
    r = _number(d, i)
    return float(r.n) if r.kind == _Kind.Integer else r.x
_WHOLE_TENS: list[u64] = [1, 10, 100, 1000, 10000, 100000, 1000000, 10000000, 100000000]

# Goes over the whole text and notes its values. An empty list when something is wrong with it.
def _scan(d: list[u8]) -> list[u64]:
    none: list[u64] = []
    cells: list[u64] = []
    cells.reserve(len(d) // 5 + 16)             # as many as usual, so that the list seldom has to move
    around: list[int] = []                      # the containers around the innermost one
    top = -1                                    # the innermost container that is open
    members: u64 = 0                            # of it, so far
    in_obj = False
    i = 0
    while True:
        c = d[i]                                # a value starts here
        if c == 34:
            i += 1
            j = _text_end(d, i)
            if d[j] == 34: cells.append(u64(i) << 4 | 3)
            else:
                j = _end_escaped(d, j)
                if j < 0: return none
                cells.append(u64(i) << 4 | 4)
            i = j + 1
        elif 48 <= c <= 57 or c == 45:
            cells.append(u64(i) << 4 | 5)
            k = i + 1 if c == 45 else i
            j = _digits_end(d, k)
            if j == k or d[k] == 48 and j > k + 1:
                if j != k or _word_kind(d, k) != (8 << 4 | 9): return none
                cells[-1] = u64(i) << 4 | 9     # -Infinity
                i = k + 8
            else:
                i = j
                if d[i] == 46:
                    i = _digits_end(d, j + 1)
                    if i == j + 1: return none
                if d[i] | 32 == 101:
                    k = i + 1
                    if d[k] == 43 or d[k] == 45: k += 1
                    i = _digits_end(d, k)
                    if i == k: return none
        elif c == 123 or c == 91:
            around.append(top << 1 | int(in_obj))
            if top >= 0: cells[top + 1] = members
            top = len(cells)
            members = 0
            in_obj = c == 123
            cells.append(u64(i) << 4 | (1 if in_obj else 2))
            cells.append(0)
            i += 1
            if d[i] <= 32: i = _skip(d, i)
            if in_obj:
                if d[i] != 125:
                    i = _name(d, cells, i)
                    if i < 0: return none
                    continue
            elif d[i] != 93: continue
            members = 0xFFFFFFFFFFFFFFFF        # empty: the end below adds one
        elif c <= 32:
            j = _skip(d, i)
            if j == i: return none
            i = j
            continue
        else:
            w = _word_kind(d, i)
            if w == 0: return none
            cells.append(u64(i) << 4 | u64(w & 15))
            i += w >> 4
        # behind a value
        while True:
            c = d[i]
            if c <= 32:
                i = _skip(d, i)
                if top < 0: return cells if i == len(d) - 16 else none
                c = d[i]
            if top < 0: return none
            members = members +% 1
            i += 1
            if c == 44:
                if in_obj:
                    i = _name(d, cells, i)
                    if i < 0: return none
                break
            if c != (125 if in_obj else 93): return none
            cells[top + 1] = u64(len(cells)) | members << 32
            before = around.pop()
            top = before >> 1
            in_obj = before & 1 == 1
            if top >= 0: members = cells[top + 1]

# Notes the name at i and gives the place behind its colon, or -1
@inline
def _name(d: list[u8], cells: list[u64], i: int) -> int:
    if d[i] != 34:
        i = _skip(d, i)
        if d[i] != 34: return -1
    i += 1
    j = _text_end(d, i)
    if d[j] == 34: cells.append(u64(i) << 4 | 3)
    else:
        j = _end_escaped(d, j)
        if j < 0: return -1
        cells.append(u64(i) << 4 | 4)
    j += 1
    if d[j] != 58:
        j = _skip(d, j)
        if d[j] != 58: return -1
    return j + 1

# The quote that ends a text whose first backslash or control character is at j, or -1
def _end_escaped(d: list[u8], j: int) -> int:
    while d[j] != 34:
        if d[j] < 32: return -1
        if d[j] == 92:
            c = d[j + 1]
            if c == 117:
                for k in range(j + 2, j + 6):
                    if not (48 <= d[k] <= 57 or 97 <= d[k] | 32 <= 102): return -1
                j += 6
            elif c in b'"\\/bfnrt': j += 2
            else: return -1
        else: j += 1
    return j
# The length << 4 | the kind of the word at i, or 0
def _word_kind(d: list[u8], i: int) -> int:
    w = _word_at(d, i)
    if w & 0xFFFFFFFF == 0x65757274: return 4 << 4 | 6             # true
    if w & 0xFFFFFFFFFF == 0x65736C6166: return 5 << 4 | 7         # false
    if w & 0xFFFFFFFF == 0x6C6C756E: return 4 << 4 | 8             # null
    if w & 0xFFFFFF == 0x4E614E: return 3 << 4 | 9                 # NaN
    return 8 << 4 | 9 if w == 0x7974696E69666E49 else 0            # Infinity

# For texts that hold several values one after another, or something else behind the value.
class JSONDecoder:
    _p: _Parser? = None     # of the last text: reading many values from one long text takes time in proportion to its length
    _text: str = ""
    _c: int = 0             # character _c of it is byte _b
    _b: int = 0
    def decode(self, s: str) -> Value: return loads(s)
    # The value that starts at s[idx], and the index behind it. White space before the value is not skipped.
    def raw_decode(self, s: str, idx: int = 0) -> (Value, int):
        if idx < 0: raise ValueError("idx cannot be negative")
        p = self._p
        if p is None or self._text != s:
            p = _bytes_parser(s.encode())
            self._p, self._text, self._c, self._b = p, s, 0, 0
        if len(p.d) - 1 == len(s):
            p.i = idx
            if idx > len(s): raise p.fail("Expecting value", idx)
            return (p.parse(False), p.i)
        if idx < self._c: self._c = self._b = 0
        while self._b < len(p.d) - 1 and (self._c < idx or p.d[self._b] & 192 == 128):
            self._b += 1
            if self._b == len(p.d) - 1 or p.d[self._b] & 192 != 128: self._c += 1
        p.i = self._b
        if idx > self._c: raise p.fail("Expecting value", p.i + idx - self._c)
        v = p.parse(False)
        return (v, self._c + len(p.d[self._b:p.i].decode()))

# An object of the members from values[first] on, whose names are names[start:end]
def _object(names: list[str], start: int, end: int, values: list[Value], first: int) -> dict[str, Value]: return dict(zip(names[start:end], values[first:]))

# A container that is not at its end: where its members begin, and their names if it is an object
struct _Open:
    in_obj: bool
    first: int
    start: int

class _Parser:
    d: list[u8]         # the bytes of the text, then 0
    buf: list[u8]
    seen: list[str]     # long keys met before, by a small hash: the same few tend to come back again and again. Empty until there is one
    i: int = 0          # position in d
    escapes: bool = False       # a name had a backslash: names are no longer the bytes of the text between the quotes
    # typed reading: the name of the present member of an object
    start: bool = False         # directly behind its "{"
    a: int = 0                  # the name is d[a:b], or `key` when b < 0, because it had escapes
    b: int = 0
    key: str = ""

    def fail(self, msg: str, at: int) -> JSONDecodeError:
        before = self.d[:min(at, len(self.d) - 1)].decode()
        pos = len(before) + max(0, at - len(self.d) + 1)
        line = before.count("\n") + 1
        col = pos - before.rfind("\n")
        return JSONDecodeError(f"{msg}: line {line} column {col} (char {pos})", msg=msg, doc=self.d[:-1].decode(), pos=pos, lineno=line, colno=col)

    # Next position that is not white space
    @inline
    def skip(self, i: int) -> int: return i if self.d[i] > 32 else _skip(self.d, i)

    # The value at the current position. The `whole` text may have nothing but white space around it.
    # The open containers are kept on a list instead of the call stack: depth is limited by memory only. Their members lie one behind the
    # other, those of the innermost one last, and a container is made when it ends: then its size is known.
    def parse(self, whole: bool) -> Value:
        d = self.d
        values: list[Value] = []        # members of the open containers
        names: list[str] = []           # and the names of those in objects. Behind number `n` are old ones, see name_at
        n = 0
        around: list[_Open] = []        # what is around the current container
        in_obj = False                  # the current container is an object
        first = 0                       # its members begin at values[first], their names at names[start]
        start = 0
        depth = 0
        i = self.skip(self.i) if whole else self.i
        while True:
            # one value starts at i
            c = d[i]
            v = Value.Null
            if c == 34:
                self.i = i + 1
                v = Value.Str(self.string())
                i = self.i
            elif c == 123 or c == 91:
                i = self.skip(i + 1)
                if c == 123 and d[i] == 125:
                    v = Value.Obj({})
                    i += 1
                elif c == 91 and d[i] == 93:
                    v = Value.List([])
                    i += 1
                else:
                    around.append(_Open(in_obj, first, start))
                    depth += 1
                    in_obj, first, start = c == 123, len(values), n
                    if in_obj:
                        n = self.next_name(names, n, i)
                        i = self.i
                    continue
            elif c == 45 or 48 <= c <= 57:
                x = _number(d, i)
                if x.kind == _Kind.Integer: v = Value.Int(x.n)
                elif x.kind != _Kind.Nothing: v = Value.Float(x.x)
                elif d[i + 1] == 73 and self.at(i + 1, "Infinity"): v = Value.Float(-float("inf"))
                else: raise self.fail("Expecting value", i)
                i = self.i if x.kind == _Kind.Nothing else x.end
            else:
                v = self.word(i)
                i = self.i
            # v is complete and i is behind it
            while depth > 0:
                i = self.skip(i)
                c = d[i]
                values.append(v)
                if in_obj:
                    if c == 44:
                        n = self.next_name(names, n, self.skip(i + 1))
                        i = self.i
                        break
                    if c != 125: raise self.fail("Expecting ',' delimiter", i)
                    v = Value.Obj(_object(names, start, n, values, first))
                    n = start
                else:
                    if c == 44:
                        i = self.skip(i + 1)
                        break
                    if c != 93: raise self.fail("Expecting ',' delimiter", i)
                    v = Value.List(values[first:])
                i += 1
                del values[first:]
                depth -= 1
                outer = around.pop()
                in_obj, first, start = outer.in_obj, outer.first, outer.start
            else:
                self.i = i
                if whole: self.finish()
                return v
    # Puts the name of a member at `i` on names[n], with the position left at the value, and returns n + 1. Objects of one kind have the same
    # names in the same order, and the object before had its name at this place: when it is there once more, nothing has to be read.
    @inline
    def next_name(self, names: list[str], n: int, i: int) -> int:
        d = self.d
        if n < len(names):
            old = names[n]
            j = i + 1 + len(old)
            if j < len(d) and d[j] == 34 and d[i] == 34 and not self.escapes and d[i + 1:j] == old.encode():
                self.i = j + 1
                self.colon()
            else: names[n] = self.name_at(i)
        else: names.append(self.name_at(i))
        return n + 1
    def finish(self):
        self.i = self.skip(self.i)
        if self.i != len(self.d) - 1: raise self.fail("Extra data", self.i)

    # "key" : with the position left at the value
    def name_at(self, i: int) -> str:
        d = self.d
        if d[i] != 34: raise self.fail("Expecting property name enclosed in double quotes", i)
        i += 1
        j = _plain(d, i)
        k = ""
        if d[j] == 34:
            if j - i <= 15: k = d[i:j].decode()
            else:
                if not self.seen: self.seen = [""] * 64
                h = (j - i + int(d[i]) * 5 + int(d[j - 1]) * 17) & 63
                k = self.seen[h]
                if d[i:j] != k.encode():
                    k = d[i:j].decode()
                    self.seen[h] = k
            self.i = j + 1
        else:
            self.i = i
            k = self.escaped(i, j)
            self.escapes = True
        self.colon()
        return k
    @inline
    def colon(self):
        i = self.skip(self.i)
        if self.d[i] != 58: raise self.fail("Expecting ':' delimiter", i)
        self.i = self.skip(i + 1)

    # Whether the text at i is w; goes behind it then
    def at(self, i: int, w: str) -> bool:
        for j in range(len(w)):
            if int(self.d[i + j]) != ord(w[j]): return False
        self.i = i + len(w)
        return True

    def word(self, i: int) -> Value:
        if self.at(i, "true"): return Value.Bool(True)
        if self.at(i, "false"): return Value.Bool(False)
        if self.at(i, "null"): return Value.Null
        if self.at(i, "NaN"): return Value.Float(float("nan"))
        if self.at(i, "Infinity"): return Value.Float(float("inf"))
        raise self.fail("Expecting value", i)

    # The rest of a string whose opening quote is just before self.i
    def string(self) -> str:
        a = self.i
        b = _plain(self.d, a)
        if self.d[b] != 34: return self.escaped(a, b)
        self.i = b + 1
        return self.d[a:b].decode()

    # The same, once a character at `i` ended the simple case
    def escaped(self, start: int, i: int) -> str:
        d = self.d
        n = len(d) - 1
        buf = self.buf
        buf.clear()
        a = start
        while True:
            buf += d[a:i]
            c = d[i]
            if c == 34:
                self.i = i + 1
                return buf.decode()
            if c != 92: raise self.fail("Unterminated string starting at", start - 1) if i == n else self.fail("Invalid control character at", i)
            c = d[i + 1]
            i += 2
            if c == 117:
                u = self.hex4(i, i - 1)
                i += 4
                if u >= 0xD800 and u < 0xDC00 and d[i] == 92 and d[i + 1] == 117 and i + 6 < n:
                    lo = self.hex4(i + 2, i + 1)
                    if lo >= 0xDC00 and lo < 0xE000:
                        u = 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00)
                        i += 6
                if u < 128: buf.append(u8(u))
                else: _put_utf8(buf, u)
            elif c == 110: buf.append(10)
            elif c == 34 or c == 92 or c == 47: buf.append(c)
            elif c == 116: buf.append(9)
            elif c == 114: buf.append(13)
            elif c == 98: buf.append(8)
            elif c == 102: buf.append(12)
            elif i > n: raise self.fail("Unterminated string starting at", start - 1)
            else: raise self.fail("Invalid \\escape", i - 2)
            a = i
            i = _plain(d, i)

    # Four hex digits at i; `at` is where an error is reported
    def hex4(self, i: int, at: int) -> int:
        r = 0
        if i + 4 >= len(self.d) - 1: raise self.fail("Invalid \\uXXXX escape", at)
        for k in range(i, i + 4):
            c = int(self.d[k])
            if c >= 48 and c <= 57: r = r * 16 + c - 48
            elif c >= 97 and c <= 102: r = r * 16 + c - 87
            elif c >= 65 and c <= 70: r = r * 16 + c - 55
            else: raise self.fail("Invalid \\uXXXX escape", at)
        return r

    # ---- typed reading: the position is at the value, and behind it and white space afterwards. The compiler writes the calls.
    def a_str(self) -> str:
        if self.d[self.i] != 34: raise self.fail("Expecting a string", self.i)
        self.i += 1
        s = self.string()
        self.i = self.skip(self.i)
        return s
    def an_int(self) -> int:
        c = self.d[self.i]
        if c != 45 and not 48 <= c <= 57: raise self.fail("Expecting an integer", self.i)
        x = _number(self.d, self.i)
        if x.kind != _Kind.Integer: raise self.fail("Expecting an integer of at most 64 bits" if x.kind == _Kind.Large else "Expecting an integer", self.i)
        self.i = self.skip(x.end)
        return x.n
    def an_int_in(self, lo: int, hi: int) -> int:
        at = self.i
        n = self.an_int()
        if n < lo or n > hi: raise self.fail(f"Expecting an integer from {lo} to {hi}", at)
        return n
    def a_float(self) -> float:
        c = self.d[self.i]
        if c == 45 or 48 <= c <= 57:
            x = _number(self.d, self.i)
            if x.kind != _Kind.Nothing:
                self.i = self.skip(x.end)
                return float(x.n) if x.kind == _Kind.Integer else x.x
        match self.a_value():
            case Float(x): return x                      # NaN and the like
            case _: raise self.fail("Expecting a number", self.i)
    def a_bool(self) -> bool:
        r = self.at(self.i, "true")
        if not r and not self.at(self.i, "false"): raise self.fail("Expecting true or false", self.i)
        self.i = self.skip(self.i)
        return r
    def a_value(self) -> Value:
        v = self.parse(False)
        self.i = self.skip(self.i)
        return v
    # null, and goes behind it?
    def null(self) -> bool:
        if self.d[self.i] != 110 or not self.at(self.i, "null"): return False
        self.i = self.skip(self.i)
        return True
    def open(self, c: u8, what: str):
        if self.d[self.i] != c: raise self.fail("Expecting " + what, self.i)
        cyb_deep()                      # a class can hold itself, so the reader goes as deep as the text
        self.i = self.skip(self.i + 1)
        self.start = c == 123
    # Is there an element number k in this list? The position is at it then, else behind the "]".
    def more(self, k: int) -> bool:
        c = self.d[self.i]
        if c == 93:
            self.i = self.skip(self.i + 1)
            return False
        if k > 0:
            if c != 44: raise self.fail("Expecting ',' delimiter", self.i)
            self.i = self.skip(self.i + 1)
        return True
    # Goes to the value of the next member of an object, if there is one, else behind the "}"
    def member(self) -> bool:
        d = self.d
        if d[self.i] == 125:
            self.i = self.skip(self.i + 1)
            self.start = False
            return False
        if not self.start:
            if d[self.i] != 44: raise self.fail("Expecting ',' delimiter", self.i)
            self.i = self.skip(self.i + 1)
        self.start = False
        if d[self.i] != 34: raise self.fail("Expecting property name enclosed in double quotes", self.i)
        self.a = self.i + 1
        self.b = _plain(d, self.a)
        self.i = self.b + 1
        if d[self.b] != 34:
            self.key = self.escaped(self.a, self.b)
            self.b = -1
        self.colon()
        return True
    @inline
    def named(self, s: str) -> bool: return self.d[self.a:self.b] == s.encode() if self.b >= 0 else self.key == s
    def name(self) -> str: return self.d[self.a:self.b].decode() if self.b >= 0 else self.key
    # Goes behind a value that nobody wants, which has to be correct all the same
    def drop(self):
        d = self.d
        around: list[u8] = []           # the brackets that are open
        i = self.i
        while True:
            c = d[i]
            if c == 34:
                j = _plain(d, i + 1)
                self.i = j + 1
                if d[j] != 34: self.escaped(i + 1, j)
                i = self.i
            elif c == 91 or c == 123:
                i = self.skip(i + 1)
                if d[i] == c + 2: i += 1
                else:
                    around.append(c)
                    if c == 123: i = self.pass_name(i)
                    continue
            elif c == 45 or 48 <= c <= 57:
                x = _number(d, i)
                self.i = x.end
                if x.kind == _Kind.Nothing and not self.at(i + 1, "Infinity"): raise self.fail("Expecting value", i)
                i = self.i
            else:
                self.word(i)
                i = self.i
            i = self.skip(i)
            while around:
                c = d[i]
                if c == 44:
                    i = self.skip(i + 1)
                    if around[-1] == 123: i = self.pass_name(i)
                    break
                if c != around[-1] + 2: raise self.fail("Expecting ',' delimiter", i)
                around.pop()
                i = self.skip(i + 1)
            else:
                self.i = i
                return
    def pass_name(self, i: int) -> int:
        self.name_at(i)
        return self.i

# The compiler calls these for `x: T = json.loads(text)`; `like` is an empty list that only says what T is.
def _loads_as[T](like: list[T], text) -> T:
    p = _parser(text)
    p.i = p.skip(0)
    r = __json_read(like, p)
    p.finish()
    return r
def _load_as[T](like: list[T], f) -> T: return _loads_as(like, f.read())
def _read_opt[T](like: list[T], p: _Parser) -> T?:
    if p.null(): return None
    return __json_read(like, p)
def _read_list[T](like: list[T], p: _Parser) -> list[T]:
    out: list[T] = []
    p.open(91, "a list")
    while p.more(len(out)): out.append(__json_read(like, p))
    return out
def _read_set[T](like: list[T], p: _Parser) -> set[T]: return set(_read_list(like, p))
def _read_vartuple[T](like: list[T], p: _Parser) -> tuple[T, ...]: return tuple(_read_list(like, p))
def _read_dict[K, V](keys: list[K], like: list[V], p: _Parser) -> dict[K, V]:
    out: dict[K, V] = {}
    p.open(123, "an object")
    while p.member():
        k = p.name()
        v = __json_read(like, p)
        if isinstance(keys, list[str]): out[k] = v
        else: out[int(k)] = v
    return out

def _put_utf8(buf: list[u8], u: int):
    if u >= 0xD800 and u < 0xE000: u = 0xFFFD
    if u < 0x800:
        buf.append(u8(0xC0 | u >> 6))
    else:
        if u < 0x10000: buf.append(u8(0xE0 | u >> 12))
        else:
            buf.append(u8(0xF0 | u >> 18))
            buf.append(u8(0x80 | (u >> 12 & 63)))
        buf.append(u8(0x80 | (u >> 6 & 63)))
    buf.append(u8(0x80 | (u & 63)))

# ---------------------------------------------------------------- writing

# `indent` puts every element on its own line, that many spaces deeper than its container. `separators` are the texts
# after an element and after a key: (",", ":") gives the most compact form.
def dumps(value, indent: int? = None, sort_keys: bool = False, ensure_ascii: bool = True, allow_nan: bool = True, separators: (str, str)? = None) -> str:
    comma, colon = separators ?? ((", ", ": ") if indent is None else (",", ": "))
    w = _Writer([], comma, colon, -1 if indent is None else max(indent, 0), sort_keys, ensure_ascii, allow_nan)
    w.out.reserve(256)
    _put(w, value, 0)
    return w.out.decode()

def dump(value, f, indent: int? = None, sort_keys: bool = False, ensure_ascii: bool = True, allow_nan: bool = True, separators: (str, str)? = None):
    f.write(dumps(value, indent, sort_keys, ensure_ascii, allow_nan, separators))

# Behind a backslash: the short form of a character, else 0
def _short(c: u8) -> u8:
    if c == 34 or c == 92: return c
    if c == 10: return 110
    if c == 9: return 116
    if c == 13: return 114
    if c == 8: return 98
    return 102 if c == 12 else 0

# Eight bytes at once: may one of them need a backslash (below 32, 34, 92; with `ascii` also from 127 on)? Sometimes yes for a word that
# needs none, never no for one that needs it. No sum here leaves its byte: all but the highest bit of each byte first, that one apart.
@inline
def _escapes(x: u64, ascii: bool) -> bool:
    low = x & 0x7F7F7F7F7F7F7F7F
    plain = (low + 0x6060606060606060) & ((low ^ 0x2222222222222222) + 0x7F7F7F7F7F7F7F7F) & ((low ^ 0x5C5C5C5C5C5C5C5C) + 0x7F7F7F7F7F7F7F7F)
    if ascii: return (~plain | x | low + 0x0101010101010101) & 0x8080808080808080 != 0
    return ~plain & 0x8080808080808080 != 0

# Text bytes of a word that holds the last n of a text, 1 <= n <= 8, with spaces behind them, where it had zeros
@inline
def _filled(x: u64, n: int) -> u64: return x | 0x2020202020202020 & ~(~u64(0) >> 64 - 8 * n)

# A string in quotes. Up to 15 bytes are in two words, which need no memory; names are often so short that one word takes the quotes, too
@inline
def _put_text(out: list[u8], s: str, ascii: bool):
    n = len(s.encode())
    if 0 < n <= 8:
        x = cyb_text(s, 0)
        if not _escapes(_filled(x, n), ascii):
            if n <= 6:
                out.reserve(len(out) + 8)     # cyb_append writes eight bytes and makes no room
                cyb_append(out, 34 | x << 8 | u64(0x2200000000000000) >> 48 - 8 * n, n + 2)
                return
            out.append(34)
            out += s.encode()
            out.append(34)
            return
    elif 8 < n < 16 and not _escapes(cyb_text(s, 0), ascii) and not _escapes(_filled(cyb_text(s, 1), n - 8), ascii):
        out.append(34)
        out += s.encode()
        out.append(34)
        return
    _put_long(out, s, ascii)

# Any text. `ascii`: \uXXXX for everything behind ASCII, and for the character 127 as Python
def _put_long(out: list[u8], s: str, ascii: bool):
    d = s.encode()
    n = len(d)
    i = start = 0
    out.append(34)
    while True:
        while i < n and d[i] >= 32 and d[i] != 34 and d[i] != 92 and (d[i] < 127 or not ascii): i += 1
        out += d[start:i]
        if i == n: break
        c = d[i]
        i += 1
        if _short(c) != 0:
            out.append(92)
            out.append(_short(c))
        elif c < 128: out += f"\\u{c:04x}".encode()
        else:
            more = 1 if c < 0xE0 else 2 if c < 0xF0 else 3
            u = int(c) & (63 >> more)
            for _ in range(more):
                u = u << 6 | int(d[i]) & 63
                i += 1
            if u >= 0x10000:
                out += f"\\u{0xD800 + (u - 0x10000 >> 10):04x}".encode()
                u = 0xDC00 + (u & 0x3FF)
            out += f"\\u{u:04x}".encode()
        start = i
    out.append(34)

class _Writer:
    out: list[u8]
    comma: str
    colon: str
    indent: int         # -1: everything on one line
    sort: bool
    ascii: bool         # \uXXXX for everything behind ASCII
    nan: bool

    @inline
    def raw(self, s: str): self.out += s.encode()
    def string(self, s: str): _put_text(self.out, s, self.ascii)
    def int(self, n: int): self.out += str(n).encode()
    def float(self, x: float):
        if x - x == 0.0: self.out += repr(x).encode()
        elif self.nan: self.raw("NaN" if x != x else "Infinity" if x > 0.0 else "-Infinity")
        else: raise ValueError(f"Out of range float values are not JSON compliant: {x}")
    # Before element or member number k of a container
    @inline
    def next(self, k: int, depth: int):
        if k > 0: self.raw(self.comma)
        elif depth > 1000: _far(depth)
        self.newline(depth + 1)
    def key(self, s: str, k: int, depth: int):
        self.next(k, depth)
        self.string(s)
        self.raw(self.colon)
    def close(self, c: u8, k: int, depth: int):
        if k > 0: self.newline(depth)
        self.out.append(c)
    @inline
    def newline(self, depth: int):
        if self.indent >= 0: self.new_line(depth)
    def new_line(self, depth: int):
        self.out.append(10)
        for _ in range(self.indent * depth): self.out.append(32)

    def put(self, v: Value, depth: int):
        match v:
            case Str(s): self.string(s)
            case Int(n): self.int(n)
            case Float(x): self.float(x)
            case Obj(d): self.dict(d, depth)
            case List(xs): self.list(xs, depth)
            case Bool(b): self.raw("true" if b else "false")
            case Null: self.raw("null")
            case Bytes(_): raise _no_json("bytes")
    @noinline
    def list(self, xs: list[Value], depth: int):
        self.out.append(91)
        k = 0
        for x in xs:
            self.next(k, depth)
            self.put(x, depth + 1)
            k += 1
        self.close(93, k, depth)
    @noinline
    def dict(self, d: dict[str, Value], depth: int):
        if self.sort:
            self.sorted(d, depth)
            return
        self.out.append(123)
        k = 0
        for name, x in d.items():
            self.key(name, k, depth)
            self.put(x, depth + 1)
            k += 1
        self.close(125, k, depth)
    @noinline
    def sorted(self, d: dict[str, Value], depth: int):
        self.out.append(123)
        k = 0
        for name in sorted(d.keys()):
            self.key(name, k, depth)
            self.put(d[name], depth + 1)
            k += 1
        self.close(125, k, depth)

# The same for what dumps() writes, which has to say more
def _key_in(w: _Writer, k) -> str:
    if k is None: return "null"
    else: return _key_some(w, k)
def _key_some(w: _Writer, k) -> str:
    if isinstance(k, (float, f32)):
        if not w.nan and k - k != 0.0: raise ValueError(f"Out of range float values are not JSON compliant: {k}")
        return _key(k)
    elif hasattr(k, "_is_plain"): return _key_some(w, k.value)
    else: return _key(k)
# Python sorts the keys, and not the texts that become of them: 9 stands in front of 10
def _put_sorted(w: _Writer, x, depth: int):
    keys = [k for k in x if k is not None]
    if keys and len(keys) < len(x): raise TypeError("'<' not supported between instances of 'NoneType' and the other keys")
    w.out.append(123)
    k = 0
    for first in keys:              # what the keys are is known while compiling
        if isinstance(first, (float, f32)):
            pairs = [(a, b) for a, b in x.items() if a is not None]     # (nan is never found again)
            pairs.sort(key=lambda p: p[0])
            for name, e in pairs:
                w.key(_key_in(w, name), k, depth)
                _put(w, e, depth + 1)
                k += 1
        else:
            if isinstance(first, (str, int, i8, i16, i32, u8, u16, u32, u64)): keys.sort()
            elif hasattr(first, "_is_plain"):
                if isinstance(first.value, int): keys.sort(key=lambda m: _whole(_key_in(w, m)))
                elif isinstance(first.value, float): keys.sort(key=lambda m: _real(_key_in(w, m)))
                else: keys.sort(key=lambda m: _key_in(w, m))
            else: keys.sort(key=lambda m: _key_in(w, m))
            for name in keys:
                w.key(_key_in(w, name), k, depth)
                _put(w, x[name], depth + 1)
                k += 1
        break
    if not keys:
        for _, e in x.items():
            w.key("null", k, depth)
            _put(w, e, depth + 1)
            k += 1
    w.close(125, k, depth)
def _whole(s: str) -> int: return int(s)
def _real(s: str) -> float: return float(s)

def _far(depth: int):
    cyb_deep()
    if depth > 100000: raise ValueError("Circular reference detected, or nested more than 100000 deep")
def _no_json(name: str) -> TypeError: return TypeError(f"Object of type {name} is not JSON serializable")
# Writes a value of any type; what it is, is known while compiling
def _put(w: _Writer, x, depth: int):
    if x is None: w.raw("null")
    else: _put_some(w, x, depth)
def _put_some(w: _Writer, x, depth: int):
    if isinstance(x, Value): w.put(x, depth)
    elif isinstance(x, bool): w.raw("true" if x else "false")
    elif isinstance(x, (int, i8, i16, i32, u8, u16, u32)): w.int(x)
    elif isinstance(x, (float, f32)): w.float(x)
    elif isinstance(x, str): w.string(x)
    elif isinstance(x, list[u8]): raise _no_json("bytes")
    elif isinstance(x, (list, tuple)):
        w.out.append(91)
        k = 0
        for e in x:
            w.next(k, depth)
            _put(w, e, depth + 1)
            k += 1
        w.close(93, k, depth)
    elif isinstance(x, (dict, _Counter, _defaultdict, _OrderedDict)):
        if w.sort: _put_sorted(w, x, depth)
        else:
            w.out.append(123)
            k = 0
            for name, e in x.items():
                w.key(_key_in(w, name), k, depth)
                _put(w, e, depth + 1)
                k += 1
            w.close(125, k, depth)
    elif hasattr(x, "to_json"): w.put(x.to_json(), depth)
    elif w.sort: w.put(_deep(x), depth)
    else: __json_put(w, x, depth)
