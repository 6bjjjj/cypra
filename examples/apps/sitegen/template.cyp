# A small template engine in the style of Jinja.
#
#   env = Environment(folder_loader("templates"));  env.render("post.html", json.of({"title": "Hi"}))
#
#   {{ page.title | upper }}  {% for p in posts %}..{% else %}..{% endfor %}  {% if a and not b %}..{% elif %}..{% endif %}
#   {% include "nav.html" %}  {% extends "base.html" %}  {% block main %}..{% endblock %}  {% set x = 1 %}  {# comment #}
import json
import os
import re
from datetime import datetime
from json import Value

class TemplateError(Exception):
    pass

def fail(message, line) -> Never:
    raise TemplateError(f"{message} (line {line})")

ESCAPES = {"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&#34;", "'": "&#39;"}

def html_escape(s):
    return "".join([ESCAPES.get(c, c) for c in s])

# --- expressions: a tree of small classes, each of which can compute its value

# The variables of a template; the body of a loop or an included file gets a scope of its own inside of the outer one
class Scope:
    values: dict[str, Value]
    parent: Scope? = None

    def lookup(self, name):
        scope = self
        while True:
            if name in scope.values:
                return scope.values[name]
            if scope.parent is None:
                return None
            scope = scope.parent

    def child(self):
        return Scope({}, self)

class Expr:
    def eval(self, scope: Scope) -> Value:
        raise NotImplementedError("eval")

class Const(Expr):
    value: Value
    def eval(self, scope):
        return self.value

class Name(Expr):
    path: list[str]
    line: int
    def eval(self, scope):
        value = scope.lookup(self.path[0])
        for key in self.path[1:]:
            if value is None:
                break
            match value:
                case Value.Obj(d): value = d.get(key)
                case Value.List(xs) if key.lstrip("-").isdigit():
                    i = int(key)
                    value = xs[i] if -len(xs) <= i < len(xs) else None
                case _: value = None
        return value ?? Value.Null

class Not(Expr):
    body: Expr
    def eval(self, scope):
        return Value.Bool(not self.body.eval(scope))

OPS = {
    "==": lambda a, b: a == b,
    "!=": lambda a, b: a != b,
    "<": lambda a, b: order(a, b) < 0,
    ">": lambda a, b: order(a, b) > 0,
    "<=": lambda a, b: order(a, b) <= 0,
    ">=": lambda a, b: order(a, b) >= 0,
    "in": lambda a, b: a.as_str() in b.as_str() if b.kind() == "string" else a in b,
}

def order(a, b):
    if a.kind() == "string" and b.kind() == "string":
        x, y = a.as_str(), b.as_str()
        return (x > y) - (x < y)
    m, n = a.as_float(), b.as_float()
    return (m > n) - (m < n)

class Binary(Expr):
    op: str
    left: Expr
    right: Expr
    def eval(self, scope):
        a = self.left.eval(scope)
        if self.op == "and":
            return self.right.eval(scope) if a else a
        if self.op == "or":
            return a if a else self.right.eval(scope)
        b = self.right.eval(scope)
        if self.op in OPS:
            return Value.Bool(OPS[self.op](a, b))
        if self.op == "~":
            return Value.Str(to_text(a) + to_text(b))
        if a.kind() == "int" and b.kind() == "int":
            x, y = a.as_int(), b.as_int()
            return Value.Int(x + y if self.op == "+" else x - y if self.op == "-" else x * y)
        p, q = a.as_float(), b.as_float()
        return Value.Float(p + q if self.op == "+" else p - q if self.op == "-" else p * q)

class Filter(Expr):
    body: Expr
    name: str
    args: list[Expr]
    line: int
    def eval(self, scope):
        value = self.body.eval(scope)
        args = [a.eval(scope) for a in self.args]
        if self.name not in FILTERS:
            fail(f"no filter named {self.name!r}", self.line)
        try:
            return FILTERS[self.name](value, args)
        except (TypeError, ValueError, IndexError) as e:
            fail(f"filter {self.name!r}: {e}", self.line)

def to_text(v):
    match v:
        case Value.Null: return ""
        case Value.Str(s): return s
        case Value.Bool(b): return "True" if b else "False"
        case _: return str(v)

def date_filter(v, args):
    fmt = args[0].as_str() if args else "%d %B %Y"
    return Value.Str(datetime.fromisoformat(v.as_str()).strftime(fmt))

def sort_filter(v, args):
    if not args:
        return Value.List(sorted(v.as_list(), key=lambda x: to_text(x)))
    key = args[0].as_str()
    return Value.List(sorted(v.as_list(), key=lambda x: to_text(x.get(key) ?? Value.Null)))

FILTERS = {
    "upper": lambda v, args: Value.Str(to_text(v).upper()),
    "lower": lambda v, args: Value.Str(to_text(v).lower()),
    "title": lambda v, args: Value.Str(to_text(v).title()),
    "trim": lambda v, args: Value.Str(to_text(v).strip()),
    "escape": lambda v, args: Value.Str(html_escape(to_text(v))),
    "length": lambda v, args: Value.Int(len(v)),
    "default": lambda v, args: v if v else args[0],
    "join": lambda v, args: Value.Str((args[0].as_str() if args else "").join(to_text(x) for x in v)),
    "first": lambda v, args: v[0] if v else Value.Null,
    "last": lambda v, args: v[-1] if v else Value.Null,
    "reverse": lambda v, args: Value.List(v.as_list()[::-1]),
    "round": lambda v, args: Value.Str(f"{v.as_float():.{args[0].as_int() if args else 0}f}"),
    "truncate": lambda v, args: Value.Str(to_text(v)[:args[0].as_int()] + "…" if len(to_text(v)) > args[0].as_int() else to_text(v)),
    "replace": lambda v, args: Value.Str(to_text(v).replace(args[0].as_str(), args[1].as_str())),
    "json": lambda v, args: Value.Str(json.dumps(v)),
    "date": lambda v, args: date_filter(v, args),
    "sort": lambda v, args: sort_filter(v, args),
}

# --- nodes: what a template consists of

class Node:
    def render(self, scope: Scope, env: Environment, out: list[str]):
        raise NotImplementedError("render")

class Text(Node):
    text: str
    def render(self, scope, env, out):
        out.append(self.text)

class Output(Node):
    expr: Expr
    safe: bool
    def render(self, scope, env, out):
        text = to_text(self.expr.eval(scope))
        out.append(text if self.safe else html_escape(text))

class Set(Node):
    name: str
    expr: Expr
    def render(self, scope, env, out):
        scope.values[self.name] = self.expr.eval(scope)

class If(Node):
    branches: list[(Expr, list[Node])]
    otherwise: list[Node]
    def render(self, scope, env, out):
        for cond, body in self.branches:
            if cond.eval(scope):
                return render_nodes(body, scope, env, out)
        render_nodes(self.otherwise, scope, env, out)

class For(Node):
    names: list[str]
    source: Expr
    body: list[Node]
    otherwise: list[Node]
    line: int
    def render(self, scope, env, out):
        source = self.source.eval(scope)
        items = []
        match source:
            case Value.List(xs): items = xs
            case Value.Obj(d): items = [Value.List([Value.Str(k), v]) for k, v in d.items()]
            case Value.Null: pass
            case _: fail(f"cannot loop over {source.kind()}", self.line)
        if not items:
            return render_nodes(self.otherwise, scope, env, out)
        inner = scope.child()
        for i, item in enumerate(items):
            if len(self.names) == 1:
                inner.values[self.names[0]] = item
            else:
                for name, part in zip(self.names, item):
                    inner.values[name] = part
            inner.values["loop"] = json.of({"index": json.of(i + 1), "first": json.of(i == 0), "last": json.of(i == len(items) - 1), "length": json.of(len(items))})
            render_nodes(self.body, inner, env, out)

class Include(Node):
    name: Expr
    def render(self, scope, env, out):
        render_nodes(env.get(to_text(self.name.eval(scope))).nodes, scope.child(), env, out)

class BlockNode(Node):
    name: str
    body: list[Node]
    def render(self, scope, env, out):
        body = env.overrides.get(self.name, self.body)
        render_nodes(body, scope, env, out)

def render_nodes(nodes, scope, env, out):
    for n in nodes:
        n.render(scope, env, out)

# --- parsing

TAG = re.compile(r"(\{\{-?.*?-?\}\}|\{%-?.*?-?%\}|\{#.*?#\})", re.S)
TOKEN = re.compile(r"""\s*(?:(?P<number>\d+\.\d+|\d+)|(?P<string>"[^"]*"|'[^']*')|(?P<name>[^\W\d]\w*(?:\.\w+)*)|(?P<op>==|!=|<=|>=|[-+*<>()|,~=]))""")

struct Tok:
    kind: str
    text: str

class ExprParser:
    def __init__(self, src: str, line: int):
        self.line = line
        self.toks = []
        self.pos = 0
        i = 0
        src = src.rstrip()
        while i < len(src):
            m = TOKEN.match(src, i)
            if not m:
                fail(f"unexpected {src[i:].strip()[:1]!r} in {src.strip()!r}", line)
            self.toks.append(Tok(m.lastgroup!, m.group(m.lastgroup!)))
            i = m.end()

    def peek(self):
        return self.toks[self.pos].text if self.pos < len(self.toks) else ""

    def next(self):
        if self.pos >= len(self.toks):
            fail("unexpected end of expression", self.line)
        self.pos += 1
        return self.toks[self.pos - 1]

    def accept(self, *texts):
        if self.peek() in texts and self.toks[self.pos].kind != "string":
            self.pos += 1
            return True
        return False

    def expect(self, text):
        if not self.accept(text):
            fail(f"expected {text!r} but found {self.peek() or 'the end'!r}", self.line)

    def finish(self):
        if self.pos < len(self.toks):
            fail(f"unexpected {self.peek()!r}", self.line)

    def expression(self) -> Expr:
        left = self.conjunction()
        while self.accept("or"):
            left = Binary("or", left, self.conjunction())
        return left

    def conjunction(self) -> Expr:
        left = self.negation()
        while self.accept("and"):
            left = Binary("and", left, self.negation())
        return left

    def negation(self) -> Expr:
        if self.accept("not"):
            return Not(self.negation())
        return self.comparison()

    def comparison(self) -> Expr:
        left = self.sum()
        while self.peek() in OPS:
            op = self.next().text
            left = Binary(op, left, self.sum())
        return left

    def sum(self) -> Expr:
        left = self.filtered()
        while self.peek() in ("+", "-", "*", "~"):
            op = self.next().text
            left = Binary(op, left, self.filtered())
        return left

    def filtered(self) -> Expr:
        e = self.atom()
        while self.accept("|"):
            name = self.next().text
            args = []
            if self.accept("("):
                while not self.accept(")"):
                    if args:
                        self.expect(",")
                    args.append(self.expression())
            e = Filter(e, name, args, self.line)
        return e

    def atom(self) -> Expr:
        t = self.next()
        match t.kind:
            case "number": return Const(json.loads(t.text))
            case "string": return Const(Value.Str(t.text[1:-1]))
            case "name":
                if t.text in ("true", "false", "none"):
                    return Const({"true": Value.Bool(True), "false": Value.Bool(False)}.get(t.text, Value.Null))
                return Name(t.text.split("."), self.line)
        if t.text == "(":
            e = self.expression()
            self.expect(")")
            return e
        if t.text == "-":
            return Binary("-", Const(Value.Int(0)), self.atom())
        fail(f"unexpected {t.text!r}", self.line)

class Template:
    nodes: list[Node]
    parent: str
    blocks: dict[str, list[Node]]

class TemplateParser:
    def __init__(self, source: str):
        self.parts = []         # (text, line, is a tag)
        self.pos = 0
        self.parent = ""
        self.blocks = {}
        line = 1
        at = 0
        trim = False
        for m in TAG.finditer(source):
            text = source[at:m.start()]
            tag = m.group()
            if trim:
                text = text.lstrip()
            if tag[2] == "-":
                text = text.rstrip()
            if text:
                self.parts.append((text, line, False))
            line += source.count("\n", at, m.start())
            if not tag.startswith("{#"):
                self.parts.append((tag, line, True))
            line += tag.count("\n")
            trim = tag[-3] == "-"
            at = m.end()
        rest = source[at:]
        if rest:
            self.parts.append((rest.lstrip() if trim else rest, line, False))

    def parse(self):
        nodes = self.body([], "", 0)[0]
        return Template(nodes, self.parent, self.blocks)

    # The nodes up to one of the tags in `ends`, that tag and its arguments
    def body(self, ends: list[str], opened: str, opened_at: int) -> (list[Node], str, str):
        nodes: list[Node] = []
        while self.pos < len(self.parts):
            text, line, is_tag = self.parts[self.pos]
            self.pos += 1
            if not is_tag:
                nodes.append(Text(text))
                continue
            inner = text[2:-2].strip("-").strip()
            if text.startswith("{{"):
                safe = False
                if m := re.search(r"\|\s*safe$", inner):
                    safe = True
                    inner = inner[:m.start()]
                p = ExprParser(inner, line)
                nodes.append(Output(p.expression(), safe))
                p.finish()
                continue
            word, _, args = inner.partition(" ")
            args = args.strip()
            if word in ends:
                return nodes, word, args
            match word:
                case "if": nodes.append(self.conditional(args, line))
                case "for": nodes.append(self.loop(args, line))
                case "set":
                    name, eq, value = args.partition("=")
                    if not eq:
                        fail("expected {% set name = value %}", line)
                    p = ExprParser(value, line)
                    nodes.append(Set(name.strip(), p.expression()))
                    p.finish()
                case "include": nodes.append(Include(ExprParser(args, line).expression()))
                case "extends": self.parent = args.strip("\"'")
                case "block":
                    inside, _, _ = self.body(["endblock"], word, line)
                    self.blocks[args] = inside
                    nodes.append(BlockNode(args, inside))
                case _: fail(f"unknown tag {word!r}", line)
        if ends:
            fail(f"{{% {opened} %}} is never closed", opened_at)
        return nodes, "", ""

    def conditional(self, args, line) -> Node:
        branches = []
        cond = ExprParser(args, line).expression()
        while True:
            body, end, rest = self.body(["elif", "else", "endif"], "if", line)
            branches.append((cond, body))
            if end == "endif":
                return If(branches, [])
            if end == "else":
                otherwise, _, _ = self.body(["endif"], "if", line)
                return If(branches, otherwise)
            cond = ExprParser(rest, line).expression()

    def loop(self, args, line) -> Node:
        m = re.fullmatch(r"(\w+(?:\s*,\s*\w+)*)\s+in\s+(.+)", args)
        if not m:
            fail("expected {% for name in value %}", line)
        names = [n.strip() for n in m.group(1).split(",")]
        source = ExprParser(m.group(2), line).expression()
        body, end, _ = self.body(["else", "endfor"], "for", line)
        otherwise = self.body(["endfor"], "for", line)[0] if end == "else" else []
        return For(names, source, body, otherwise, line)

class Environment:
    def __init__(self, loader: fn(str) -> str):
        self.loader = loader
        self.cache: dict[str, Template] = {}
        self.overrides: dict[str, list[Node]] = {}

    def get(self, name: str) -> Template:
        if name not in self.cache:
            try:
                self.cache[name] = TemplateParser(self.loader(name)).parse()
            except TemplateError as e:
                raise TemplateError(f"{name}: {e}")
        return self.cache[name]

    def render(self, name, data: Value):
        t = self.get(name)
        self.overrides = {}
        while t.parent:
            for block, body in t.blocks.items():
                self.overrides.setdefault(block, body)
            t = self.get(t.parent)
        out = []
        try:
            render_nodes(t.nodes, Scope(data.as_obj()).child(), self, out)
        except TemplateError as e:
            raise TemplateError(f"{name}: {e}")
        return "".join(out)

def folder_loader(folder):
    def load(name):
        path = os.path.join(folder, name)
        if not os.path.isfile(path):
            raise TemplateError(f"template {name!r} not found")
        with open(path) as f:
            return f.read()
    return load

def render_string(source, data):
    return Environment(lambda name: source).render("template", data)

# `cypra test template.cyp` runs these

def sample(source):
    data = json.loads('{"name": "<Zoë>", "n": 3, "xs": [1, 2, 3], "users": [{"id": 2, "nick": "b"}, {"id": 1, "nick": "a"}], "none": null}')
    try:
        return render_string(source, data)
    except TemplateError as e:
        return f"error: {e}"

test "values and filters":
    assert sample("{{ name }} {{ name | safe }} {{ name | upper | replace('<', '') }}") == "&lt;Zoë&gt; <Zoë> ZOË&gt;"
    assert sample("{{ xs.0 }}{{ users.1.nick }}{{ missing.thing }}{{ none | default('-') }}") == "1a-"
    assert sample("{{ n * 2 + 1 }} {{ (n + 1) | round(2) }} {{ 'a' ~ n }} {{ xs | length }}") == "7 4.00 a3 3"
    assert sample("{{ users | sort('nick') | first | json }}") == '{&#34;id&#34;: 1, &#34;nick&#34;: &#34;a&#34;}'

test "blocks of statements":
    assert sample("{% for x in xs %}{{ x }}{% if not loop.last %},{% endif %}{% endfor %}") == "1,2,3"
    assert sample("{% for x in none %}{{ x }}{% else %}empty{% endfor %}") == "empty"
    assert sample("{% if n > 5 %}a{% elif n == 3 and 2 in xs %}b{% else %}c{% endif %}") == "b"
    assert sample("a {{- 1 -}} b{# gone #}{% set y = n + 1 %}{{ y }}") == "a1b4"

test "mistakes":
    assert sample("a\n{{ n | nope }}") == "error: template: no filter named 'nope' (line 2)"
    assert sample("{% if n %}x") == "error: template: {% if %} is never closed (line 1)"
