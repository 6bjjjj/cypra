# jql: queries JSON with a small language in the style of jq.
#
#   jql '.people[] | select(.age > 30) | {name, city: .address.city}' people.json
#
# The program has three parts: a tokenizer and a parser that turn the query into a tree (the enum Expr), an evaluator that
# walks over the tree, and the command line. Every expression yields any number of values, so evaluate() is a generator:
# `.people[]` yields one value per person, `select(...)` yields its input or nothing, and `a | b` runs b once per value of a.
import argparse
import json
import re
import sys
from functools import cmp_to_key
from json import Value

class QueryError(Exception):
    pass

class ParseError(QueryError):
    pass

enum Expr:
    Identity
    Literal(value: Value)
    Var(name: str)
    Index(base: Expr, key: Expr)
    Slice(base: Expr, start: Expr?, stop: Expr?)
    Iterate(base: Expr)
    Pipe(left: Expr, right: Expr)
    Comma(left: Expr, right: Expr)
    Binary(op: str, left: Expr, right: Expr)
    Neg(body: Expr)
    Call(name: str, args: list[Expr])
    MakeList(body: Expr?)
    MakeObject(pairs: list[(Expr, Expr)])
    If(cond: Expr, then: Expr, other: Expr)
    Try(body: Expr)
    Bind(source: Expr, name: str, body: Expr)                       # source as $name | body
    Reduce(source: Expr, name: str, init: Expr, step: Expr)         # reduce source as $name (init; step)

# --- tokens

TOKEN = re.compile(r"""
    (?P<space>\s+|\#[^\n]*)
  | (?P<number>\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)
  | (?P<string>"(?:[^"\\]|\\.)*")
  | (?P<field>\.[^\W\d]\w*)
  | (?P<var>\$\w+)
  | (?P<name>[^\W\d]\w*)
  | (?P<op>\?//|//|==|!=|<=|>=|\.\.|[.\[\]{}()|,:;+\-*/%<>?])
""", re.VERBOSE)

struct Token:
    kind: str
    text: str
    pos: int

def tokenize(src):
    tokens = []
    pos = 0
    while pos < len(src):
        m = TOKEN.match(src, pos)
        if m is None:
            raise ParseError(f"unexpected character {src[pos]!r} at column {pos + 1}")
        kind = m.lastgroup
        if kind and kind != "space":
            tokens.append(Token(kind, m.group(), pos))
        pos = m.end()
    tokens.append(Token("end", "", pos))
    return tokens

# --- parser: one method per level of the grammar, from loose (|) to tight (.field)

# operator: how tightly it binds
BINARY = {"//": 1, "or": 2, "and": 3, "==": 4, "!=": 4, "<": 4, "<=": 4, ">": 4, ">=": 4, "+": 5, "-": 5, "*": 6, "/": 6, "%": 6}
KEYWORDS = {"if", "then", "elif", "else", "end", "as", "reduce", "and", "or"}

class Parser:
    def __init__(self, src: str):
        self.tokens = tokenize(src)
        self.pos = 0

    @property
    def tok(self):
        return self.tokens[self.pos]

    def advance(self):
        t = self.tok
        self.pos += 1
        return t

    def accept(self, *texts):
        if self.tok.text in texts and self.tok.kind in ("op", "name"):
            return self.advance()
        return None

    def expect(self, text):
        t = self.accept(text)
        if t is None:
            found = repr(self.tok.text) if self.tok.text else "the end"
            raise ParseError(f"expected {text!r} but found {found} at column {self.tok.pos + 1}")
        return t

    def parse(self):
        if self.tok.kind == "end":
            return Expr.Identity
        e = self.pipe()
        if self.tok.kind != "end":
            raise ParseError(f"unexpected {self.tok.text!r} at column {self.tok.pos + 1}")
        return e

    def pipe(self) -> Expr:
        left = self.comma()
        if self.accept("as"):
            name = self.variable()
            self.expect("|")
            return Expr.Bind(left, name, self.pipe())
        while self.accept("|"):
            left = Expr.Pipe(left, self.pipe())
        return left

    def variable(self):
        if self.tok.kind != "var":
            raise ParseError(f"expected a variable at column {self.tok.pos + 1}")
        return self.advance().text[1:]

    def comma(self) -> Expr:
        left = self.binary(1)
        while self.accept(","):
            left = Expr.Comma(left, self.binary(1))
        return left

    def binary(self, level) -> Expr:
        left = self.unary()
        while self.tok.text in BINARY and BINARY[self.tok.text] >= level:
            op = self.advance().text
            left = Expr.Binary(op, left, self.binary(BINARY[op] + 1))
        return left

    def unary(self) -> Expr:
        if self.accept("-"):
            return Expr.Neg(self.unary())
        return self.postfix(self.primary())

    def primary(self) -> Expr:
        t = self.advance()
        match t.kind:
            case "number":
                return Expr.Literal(json.loads(t.text))
            case "string":
                return Expr.Literal(json.loads(t.text))
            case "field":
                return Expr.Index(Expr.Identity, Expr.Literal(Value.Str(t.text[1:])))
            case "var":
                return Expr.Var(t.text[1:])
            case "name" if t.text not in KEYWORDS:
                return self.call(t.text)
        if t.text == ".":
            if self.tok.kind == "string":
                return Expr.Index(Expr.Identity, Expr.Literal(json.loads(self.advance().text)))
            return Expr.Identity
        if t.text == "..":
            return Expr.Call("recurse", [])
        if t.text == "(":
            e = self.pipe()
            self.expect(")")
            return e
        if t.text == "[":
            if self.accept("]"):
                return Expr.MakeList(None)
            e = self.pipe()
            self.expect("]")
            return Expr.MakeList(e)
        if t.text == "{":
            return self.object()
        if t.text == "if":
            return self.conditional()
        if t.text == "reduce":
            source = self.unary()
            self.expect("as")
            name = self.variable()
            self.expect("(")
            init = self.pipe()
            self.expect(";")
            step = self.pipe()
            self.expect(")")
            return Expr.Reduce(source, name, init, step)
        found = repr(t.text) if t.text else "end of query"
        raise ParseError(f"unexpected {found} at column {t.pos + 1}")

    def conditional(self) -> Expr:
        cond = self.pipe()
        self.expect("then")
        then = self.pipe()
        if self.accept("elif"):
            return Expr.If(cond, then, self.conditional())
        other = self.pipe() if self.accept("else") else Expr.Identity
        self.expect("end")
        return Expr.If(cond, then, other)

    def call(self, name) -> Expr:
        if name in ("true", "false", "null"):
            return Expr.Literal(json.loads(name))
        args = []
        if self.accept("("):
            args.append(self.pipe())
            while self.accept(";"):
                args.append(self.pipe())
            self.expect(")")
        return Expr.Call(name, args)

    def object(self) -> Expr:
        pairs = []
        while not self.accept("}"):
            if pairs:
                self.expect(",")
            t = self.advance()
            if t.text == "(":
                key = self.pipe()
                self.expect(")")
                self.expect(":")
                pairs.append((key, self.binary(1)))
                continue
            if t.kind == "string":
                name = json.loads(t.text).as_str()
            elif t.kind == "name":
                name = t.text
            elif t.kind == "var":
                pairs.append((Expr.Literal(Value.Str(t.text[1:])), Expr.Var(t.text[1:])))
                continue
            else:
                raise ParseError(f"bad object key {t.text!r} at column {t.pos + 1}")
            key = Expr.Literal(Value.Str(name))
            value = self.binary(1) if self.accept(":") else Expr.Index(Expr.Identity, key)
            pairs.append((key, value))
        return Expr.MakeObject(pairs)

    def postfix(self, e: Expr) -> Expr:
        while True:
            if self.tok.kind == "field":
                e = Expr.Index(e, Expr.Literal(Value.Str(self.advance().text[1:])))
            elif self.accept("?"):
                e = Expr.Try(e)
            elif self.accept("["):
                if self.accept("]"):
                    e = Expr.Iterate(e)
                    continue
                start = None if self.tok.text == ":" else self.pipe()
                if self.accept(":"):
                    stop = None if self.tok.text == "]" else self.pipe()
                    e = Expr.Slice(e, start, stop)
                else:
                    e = Expr.Index(e, start!)
                self.expect("]")
            else:
                return e

# --- values: the order of JSON values, truth, indexing and arithmetic as in jq

ORDER = ["null", "bool", "int", "string", "array", "object"]

def rank(v):
    kind = v.kind()
    if kind == "bool":
        return 2 if v.as_bool() else 1
    if kind == "float":
        kind = "int"
    return ORDER.index(kind) + 1 if kind != "null" else 0

def compare(a: Value, b: Value) -> int:
    ra, rb = rank(a), rank(b)
    if ra != rb:
        return -1 if ra < rb else 1
    match (a, b):
        case (Value.Str(x), Value.Str(y)):
            return (x > y) - (x < y)
        case (Value.List(xs), Value.List(ys)):
            for x, y in zip(xs, ys):
                c = compare(x, y)
                if c:
                    return c
            return len(xs) - len(ys)
        case (Value.Obj(xs), Value.Obj(ys)):
            c = compare(json.of(sorted(xs)), json.of(sorted(ys)))
            if c:
                return c
            for k in sorted(xs):
                c = compare(xs[k], ys[k])
                if c:
                    return c
            return 0
        case (Value.Null, _) | (Value.Bool(_), _):
            return 0
        case _:
            m, n = a.as_float(), b.as_float()
            return (m > n) - (m < n)

def truthy(v):
    return not (v.is_null() or v == Value.Bool(False))

# Whole numbers are printed without a fraction
def number(x):
    return Value.Int(int(x)) if x == int(x) and abs(x) < 1e15 else Value.Float(x)

def type_name(v):
    kind = v.kind()
    return {"bool": "boolean", "int": "number", "float": "number"}.get(kind, kind)

def show(v):
    text = json.dumps(v, ensure_ascii=False)
    return text if len(text) < 30 else text[:27] + "..."

def index(v, key):
    match (v, key):
        case (Value.Null, _):
            return Value.Null
        case (Value.Obj(d), Value.Str(k)):
            return d.get(k, Value.Null)
        case (Value.List(xs), Value.Int(i)):
            return xs[i] if -len(xs) <= i < len(xs) else Value.Null
        case _:
            raise QueryError(f"cannot index {type_name(v)} with {show(key)}")

def arithmetic(op, a, b):
    match (op, a, b):
        case ("+", Value.Null, x):
            return x
        case ("+", x, Value.Null):
            return x
        case ("+", Value.Str(x), Value.Str(y)):
            return Value.Str(x + y)
        case ("+", Value.List(x), Value.List(y)):
            return Value.List(x + y)
        case ("-", Value.List(x), Value.List(y)):
            return Value.List([e for e in x if e not in y])
        case ("+", Value.Obj(x), Value.Obj(y)):
            merged = x.copy()
            merged.update(y)
            return Value.Obj(merged)
        case ("*", Value.Str(x), Value.Int(n)):
            return Value.Str(x * n) if n > 0 else Value.Null
        case ("/", Value.Str(x), Value.Str(y)):
            return json.of(x.split(y))
    if type_name(a) != "number" or type_name(b) != "number":
        raise QueryError(f"cannot use {op} on {type_name(a)} ({show(a)}) and {type_name(b)} ({show(b)})")
    x, y = a.as_float(), b.as_float()
    match op:
        case "+": return number(x + y)
        case "-": return number(x - y)
        case "*": return number(x * y)
    if y == 0:
        raise QueryError(f"{show(a)} and {show(b)} cannot be divided because the divisor is zero")
    return number(x / y) if op == "/" else Value.Int(int(x) % int(y))

# --- evaluation: every expression yields any number of values

def evaluate(e: Expr, v: Value, env: dict[str, Value]) -> Iterator[Value]:
    match e:
        case Identity:
            yield v
        case Literal(value):
            yield value
        case Var(name):
            if name not in env:
                raise QueryError(f"${name} is not defined")
            yield env[name]
        case Index(base, key):
            for b in evaluate(base, v, env):
                for k in evaluate(key, v, env):
                    yield index(b, k)
        case Slice(base, start, stop):
            for b in evaluate(base, v, env):
                i = first(start, v, env).as_int() if start else 0
                j = first(stop, v, env).as_int() if stop else len(b)
                match b:
                    case Str(s): yield Value.Str(s[i:j])
                    case _: yield Value.List(b.as_list()[i:j])
        case Iterate(base):
            for b in evaluate(base, v, env):
                match b:
                    case List(xs): yield from xs
                    case Obj(d): yield from d.values()
                    case _: raise QueryError(f"cannot iterate over {type_name(b)} ({show(b)})")
        case Pipe(left, right):
            for x in evaluate(left, v, env):
                yield from evaluate(right, x, env)
        case Comma(left, right):
            yield from evaluate(left, v, env)
            yield from evaluate(right, v, env)
        case Neg(body):
            for x in evaluate(body, v, env):
                yield arithmetic("-", Value.Int(0), x)
        case Binary(op, left, right):
            yield from binary(op, left, right, v, env)
        case MakeList(None):
            yield Value.List([])
        case MakeList(body):
            yield Value.List(list(evaluate(body!, v, env)))
        case MakeObject(pairs):
            yield from make_objects(pairs, 0, v, env)
        case If(cond, then, other):
            for c in evaluate(cond, v, env):
                yield from evaluate(then if truthy(c) else other, v, env)
        case Try(body):
            try:
                yield from evaluate(body, v, env)
            except (QueryError, TypeError):
                pass
        case Bind(source, name, body):
            for x in evaluate(source, v, env):
                yield from evaluate(body, v, env | {name: x})
        case Reduce(source, name, init, step):
            acc = first(init, v, env)
            for x in evaluate(source, v, env):
                acc = first(step, acc, env | {name: x})
            yield acc
        case Call(name, args):
            yield from call(name, args, v, env)

# The first value of an expression that is used where one value is needed
def first(e, v, env):
    for x in evaluate(e, v, env):
        return x
    raise QueryError("expression has no value")

def binary(op, left, right, v, env):
    match op:
        case "and":
            yield Value.Bool(truthy(first(left, v, env)) and truthy(first(right, v, env)))
        case "or":
            yield Value.Bool(truthy(first(left, v, env)) or truthy(first(right, v, env)))
        case "//":
            found = False
            for x in evaluate(left, v, env):
                if truthy(x):
                    found = True
                    yield x
            if not found:
                yield from evaluate(right, v, env)
        case _:
            for b in evaluate(right, v, env):
                for a in evaluate(left, v, env):
                    if op in COMPARE:
                        yield Value.Bool(COMPARE[op](compare(a, b)))
                    else:
                        yield arithmetic(op, a, b)

COMPARE = {
    "==": lambda c: c == 0, "!=": lambda c: c != 0, "<": lambda c: c < 0,
    "<=": lambda c: c <= 0, ">": lambda c: c > 0, ">=": lambda c: c >= 0,
}

# {a: (1, 2), b: (3, 4)} makes four objects: one for every combination
def make_objects(pairs, i, v, env) -> Iterator[Value]:
    if i == len(pairs):
        yield Value.Obj({})
        return
    key, value = pairs[i]
    for k in evaluate(key, v, env):
        for x in evaluate(value, v, env):
            for rest in make_objects(pairs, i + 1, v, env):
                yield Value.Obj({k.as_str(): x} | rest.as_obj())

def recurse(v) -> Iterator[Value]:
    yield v
    match v:
        case List(xs):
            for x in xs:
                yield from recurse(x)
        case Obj(d):
            for x in d.values():
                yield from recurse(x)
        case _: pass

# functions without arguments: value -> value
SIMPLE = {
    "length": lambda v: Value.Int(0 if v.is_null() else len(v)),
    "keys": lambda v: json.of(sorted(v.keys())),
    "type": lambda v: Value.Str(type_name(v)),
    "not": lambda v: Value.Bool(not truthy(v)),
    "sort": lambda v: Value.List(sorted(v.as_list(), key=cmp_to_key(compare))),
    "reverse": lambda v: Value.List(v.as_list()[::-1]),
    "add": lambda v: add(v.as_list()),
    "tostring": lambda v: v if v.kind() == "string" else Value.Str(json.dumps(v, ensure_ascii=False)),
    "tonumber": lambda v: to_number(v),
    "ascii_upcase": lambda v: Value.Str(v.as_str().upper()),
    "ascii_downcase": lambda v: Value.Str(v.as_str().lower()),
    "floor": lambda v: number(v.as_float() // 1),
    "to_entries": lambda v: Value.List([Value.Obj({"key": Value.Str(k), "value": x}) for k, x in v.items()]),
    "from_entries": lambda v: Value.Obj({e["key"].as_str(): e["value"] for e in v}),
    "any": lambda v: Value.Bool(any(truthy(x) for x in v)),
    "all": lambda v: Value.Bool(all(truthy(x) for x in v)),
    "first": lambda v: index(v, Value.Int(0)),
    "last": lambda v: index(v, Value.Int(-1)),
    "flatten": lambda v: Value.List(list(flatten(v))),
}

def add(xs):
    total = Value.Null
    for x in xs:
        total = arithmetic("+", total, x)
    return total

def to_number(v):
    if type_name(v) == "number":
        return v
    try:
        return number(float(v.as_str()))
    except ValueError:
        raise QueryError(f"cannot parse {show(v)} as a number")

def flatten(v) -> Iterator[Value]:
    for x in v.as_list():
        if x.kind() == "array":
            yield from flatten(x)
        else:
            yield x

# [(key, [elements with this key])] in the order of the keys
def grouped(xs, key):
    pairs = [(key(x), x) for x in xs]
    pairs.sort(key=cmp_to_key(lambda a, b: compare(a[0], b[0])))
    groups = []
    for k, x in pairs:
        if groups and compare(groups[-1][0], k) == 0:
            groups[-1][1].append(x)
        else:
            groups.append((k, [x]))
    return groups

def call(name, args, v, env) -> Iterator[Value]:
    if not args and name in SIMPLE:
        yield SIMPLE[name](v)
        return
    match (name, len(args)):
        case ("empty", 0):
            return
        case ("error", 0):
            raise QueryError(v.as_str())
        case ("values", 0):
            if not v.is_null():
                yield v
        case ("recurse", 0):
            yield from recurse(v)
        case ("select", 1):
            for c in evaluate(args[0], v, env):
                if truthy(c):
                    yield v
        case ("map", 1):
            yield Value.List([y for x in v for y in evaluate(args[0], x, env)])
        case ("sort_by", 1):
            yield Value.List([x for _, group in grouped(v, lambda x: first(args[0], x, env)) for x in group])
        case ("group_by", 1):
            yield Value.List([Value.List(group) for _, group in grouped(v, lambda x: first(args[0], x, env))])
        case ("unique_by", 1):
            yield Value.List([group[0] for _, group in grouped(v, lambda x: first(args[0], x, env))])
        case ("unique", 0):
            yield Value.List([k for k, _ in grouped(v, lambda x: x)])
        case ("min", 0) | ("max", 0):
            groups = grouped(v, lambda x: x)
            yield (groups[0][0] if name == "min" else groups[-1][0]) if groups else Value.Null
        case ("min_by", 1) | ("max_by", 1):
            groups = grouped(v, lambda x: first(args[0], x, env))
            yield (groups[0][1][0] if name == "min_by" else groups[-1][1][-1]) if groups else Value.Null
        case ("with_entries", 1):
            entries = SIMPLE["to_entries"](v)
            yield SIMPLE["from_entries"](Value.List([y for x in entries for y in evaluate(args[0], x, env)]))
        case ("has", 1):
            key = first(args[0], v, env)
            yield Value.Bool(key.as_str() in v if v.kind() == "object" else 0 <= key.as_int() < len(v))
        case ("join", 1):
            sep = first(args[0], v, env).as_str()
            yield Value.Str(sep.join(x.as_str() if x.kind() == "string" else "" if x.is_null() else json.dumps(x) for x in v))
        case ("split", 1):
            yield json.of(v.as_str().split(first(args[0], v, env).as_str()))
        case ("startswith", 1):
            yield Value.Bool(v.as_str().startswith(first(args[0], v, env).as_str()))
        case ("test", 1):
            yield Value.Bool(re.search(first(args[0], v, env).as_str(), v.as_str()) is not None)
        case ("range", 1):
            for i in range(first(args[0], v, env).as_int()):
                yield Value.Int(i)
        case ("range", 2):
            for i in range(first(args[0], v, env).as_int(), first(args[1], v, env).as_int()):
                yield Value.Int(i)
        case _:
            raise QueryError(f"{name}/{len(args)} is not defined")

# --- command line

# All JSON values of a text, one after another
def documents(text):
    decoder = json.JSONDecoder()
    pos = 0
    while pos < len(text):
        if text[pos].isspace():
            pos += 1
            continue
        value, pos = decoder.raw_decode(text, pos)
        yield value

# Runs a query on one document and returns the results as text; used by the tests below
def ask(query, text):
    return [json.dumps(v, ensure_ascii=False) for v in evaluate(Parser(query).parse(), json.loads(text), {})]

def main():
    p = argparse.ArgumentParser("jql", description="Queries JSON.")
    query = p.add_argument("query")
    files = p.add_list("files", help="JSON files; standard input when there are none")
    compact = p.add_flag("--compact", "-c", help="one line per result")
    raw = p.add_flag("--raw", "-r", help="strings without quotes")
    slurp = p.add_flag("--slurp", "-s", help="read all documents into one array")
    sort_keys = p.add_flag("--sort-keys", "-S")
    lines = p.add_flag("--lines", help="one JSON document per line")
    p.parse_args()
    try:
        expr = Parser(query.value).parse()
        texts = [open(f).read() for f in files.value] or [sys.stdin.read()]
        docs = []
        for text in texts:
            if lines.value:
                docs += [json.loads(line) for line in text.splitlines() if line.strip()]
            else:
                docs += list(documents(text))
        if slurp.value:
            docs = [Value.List(docs)]
        for doc in docs:
            for result in evaluate(expr, doc, {}):
                match result:
                    case Str(s) if raw.value:
                        print(s)
                    case _:
                        print(json.dumps(result, indent=None if compact.value else 2, sort_keys=sort_keys.value,
                                         ensure_ascii=False, separators=(",", ":") if compact.value else None))
    except ParseError as e:
        print(f"jql: syntax error: {e}", file=sys.stderr)
        exit(3)
    except json.JSONDecodeError as e:
        print(f"jql: bad JSON: {e}", file=sys.stderr)
        exit(2)
    except OSError as e:
        print(f"jql: {e}", file=sys.stderr)
        exit(2)
    except (QueryError, TypeError) as e:
        print(f"jql: {e}", file=sys.stderr)
        exit(5)

# `cypra test jql.cyp` runs these

PEOPLE = '[{"name": "Zoë", "age": 31, "tags": ["a", "b"]}, {"name": "Ali", "age": 25, "tags": []}, {"name": "Bo", "tags": ["b"]}]'

test "paths and pipes":
    assert ask(".[0].name, .[-1].name", PEOPLE) == ['"Zoë"', '"Bo"']
    assert ask(".[] | .tags[]", PEOPLE) == ['"a"', '"b"', '"b"']
    assert ask(".[1:] | length", PEOPLE) == ["2"]
    assert ask('."a b".c, .["a b"]?', '{"a b": {"c": 1}}') == ["1", '{"c": 1}']

test "building and grouping":
    assert ask("map({name, old: ((.age // 0) > 30)}) | .[0]", PEOPLE) == ['{"name": "Zoë", "old": true}']
    assert ask("group_by(.tags | length) | map([.[] | .name])", PEOPLE) == ['[["Ali"], ["Bo"], ["Zoë"]]']
    assert ask("reduce .[] as $p (0; . + ($p.age // 0))", PEOPLE) == ["56"]
    assert ask("{a: (1, 2), b: 3}", "null") == ['{"a": 1, "b": 3}', '{"a": 2, "b": 3}']

test "precedence":
    assert ask("1 + 2 * 3 - 4 / 2, -(1 + 1) < 0 and true", "null") == ["5", "true"]

test "errors have a place":
    try:
        ask(".a | [1, ", "null")
        assert False
    except ParseError as e:
        assert str(e) == "unexpected end of query at column 10"
    try:
        ask(".a + 1", '{"a": "x"}')
        assert False
    except QueryError as e:
        assert str(e) == 'cannot use + on string ("x") and number (1)'
