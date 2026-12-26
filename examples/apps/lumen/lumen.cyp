# Lumen: a small dynamically typed scripting language, written in Cypra.
#
#   cypra run lumen.cyp primes.lum        runs a script
#   cypra run lumen.cyp                   interactive: type statements, an empty line runs them
#   cypra test lumen.cyp                  runs the tests at the end of this file
#
# The text goes through three stages: tokenize() cuts it into tokens, Parser turns the tokens into a tree of Expr and Stmt
# values, and Interpreter walks that tree. Everything a script can get wrong ends up as a LangError with a line number.
import sys

# ---------------------------------------------------------------- tokens
enum Token:
    Num(value: float)
    Str(value: str)
    Name(name: str)
    Key(word: str)
    Op(text: str)
    End

struct Tok:
    kind: Token
    line: int

KEYWORDS = {"let", "fn", "if", "else", "while", "for", "in", "return", "print", "true", "false", "nil", "and", "or", "not", "break", "continue"}
TWO_CHAR = {"==", "!=", "<=", ">=", "=>"}

class LangError(Exception):
    line: int = 0
    def __str__(self): return f"line {self.line}: {self.message}"
class LexError(LangError): pass
class ParseError(LangError): pass
class EvalError(LangError): pass

def tokenize(src):
    i = 0
    line = 1
    n = len(src)
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1
            i += 1
        elif c.isspace():
            i += 1
        elif c == "#":
            while i < n and src[i] != "\n":
                i += 1
        elif c.isdigit():
            start = i
            while i < n and (src[i].isdigit() or src[i] == "."):
                i += 1
            try:
                yield Tok(Token.Num(float(src[start:i])), line)
            except ValueError:
                raise LexError(f"bad number {src[start:i]!r}", line)
        elif c.isalpha() or c == "_":
            start = i
            while i < n and (src[i].isalnum() or src[i] == "_"):
                i += 1
            word = src[start:i]
            yield Tok(Token.Key(word) if word in KEYWORDS else Token.Name(word), line)
        elif c == '"':
            parts = []
            i += 1
            while i < n and src[i] != '"':
                if src[i] == "\\" and i + 1 < n:
                    i += 1
                    parts.append({"n": "\n", "t": "\t"}.get(src[i], src[i]))
                else:
                    parts.append(src[i])
                i += 1
            if i >= n:
                raise LexError("unterminated string", line)
            i += 1
            yield Tok(Token.Str("".join(parts)), line)
        elif src[i:i + 2] in TWO_CHAR:
            yield Tok(Token.Op(src[i:i + 2]), line)
            i += 2
        elif c in "+-*/%<>=()[]{},;:.":
            yield Tok(Token.Op(c), line)
            i += 1
        else:
            raise LexError(f"unexpected character {c!r}", line)
    yield Tok(Token.End, line)

# ---------------------------------------------------------------- the tree

enum Expr:
    Const(value: Value)
    Var(name: str, line: int)
    Assign(name: str, value: Expr, line: int)
    Neg(operand: Expr, line: int)
    Not(operand: Expr)
    Binary(op: str, left: Expr, right: Expr, line: int)
    And(left: Expr, right: Expr)
    Or(left: Expr, right: Expr)
    Call(callee: Expr, args: list[Expr], line: int)
    Func(name: str, params: list[str], body: list[Stmt])
    ListLit(items: list[Expr])
    MapLit(items: list[(Expr, Expr)])
    Index(target: Expr, index: Expr, line: int)
    SetIndex(target: Expr, index: Expr, value: Expr, line: int)

enum Stmt:
    Let(name: str, value: Expr)
    Do(value: Expr)
    Print(values: list[Expr])
    If(cond: Expr, then: list[Stmt], other: list[Stmt])
    While(cond: Expr, body: list[Stmt])
    For(name: str, source: Expr, body: list[Stmt], line: int)
    Return(value: Expr?)
    Break
    Continue

# The values of a running script. Lists, maps and functions are shared by reference, as in Cypra itself.
enum Value:
    Nil
    Bool(b: bool)
    Num(n: float)
    Str(s: str)
    List(items: list[Value])
    Map(items: dict[str, Value])
    Fn(f: Closure)
    Native(f: Builtin)

# One scope: a block, a call or the whole script. Closures keep the scope they were created in alive.
class Env:
    vars: dict[str, Value]
    parent: Env?

    def lookup(self, name):
        env = self
        while env is not None:
            if name in env.vars:
                return env.vars[name]
            env = env.parent
        return None

    def assign(self, name, value):
        env = self
        while env is not None:
            if name in env.vars:
                env.vars[name] = value
                return True
            env = env.parent
        return False

class Builtin:                       # a function of Lumen written in Cypra
    name: str
    arity: int
    call: fn(list[Value]) -> Value

class Closure:
    name: str
    params: list[str]
    body: list[Stmt]
    env: Env

# ---------------------------------------------------------------- the parser

PRECEDENCE = {"or": 1, "and": 2, "==": 3, "!=": 3, "<": 4, ">": 4, "<=": 4, ">=": 4, "+": 5, "-": 5, "*": 6, "/": 6, "%": 6}

class Parser:
    def __init__(self, toks: list[Tok]):
        self.toks = toks
        self.pos = 0

    @property
    def line(self): return self.toks[self.pos].line

    def peek(self): return self.toks[self.pos].kind

    def advance(self):
        t = self.toks[self.pos]
        self.pos += 1
        return t.kind

    def accept(self, *texts):
        match self.peek():
            case Op(t) if t in texts: pass
            case Key(t) if t in texts: pass
            case _: return False
        self.pos += 1
        return True

    def expect(self, text):
        if not self.accept(text):
            raise ParseError(f"expected {text!r} but found {show_token(self.peek())}", self.line)

    def name(self):
        match self.advance():
            case Name(n): return n
            case t:
                self.pos -= 1
                raise ParseError(f"expected a name but found {show_token(t)}", self.line)

    def program(self):
        out = []
        while self.peek() != Token.End:
            out.append(self.statement())
        return out

    def block(self) -> list[Stmt]:
        self.expect("{")
        out = []
        while not self.accept("}"):
            if self.peek() == Token.End:
                raise ParseError("missing '}'", self.line)
            out.append(self.statement())
        return out

    def statement(self) -> Stmt:
        if self.accept("let"):
            name = self.name()
            self.expect("=")
            value = self.expression()
            self.expect(";")
            return Stmt.Let(name, value)
        if self.accept("fn"):
            name = self.name()
            return Stmt.Let(name, self.function(name))
        if self.accept("print"):
            values = [self.expression()]
            while self.accept(","):
                values.append(self.expression())
            self.expect(";")
            return Stmt.Print(values)
        if self.accept("if"):
            cond = self.expression()
            then = self.block()
            other = []
            if self.accept("else"):
                other = [self.statement()] if self.peek() == Token.Key("if") else self.block()
            return Stmt.If(cond, then, other)
        if self.accept("while"):
            cond = self.expression()
            return Stmt.While(cond, self.block())
        if self.accept("for"):
            line = self.line
            name = self.name()
            self.expect("in")
            source = self.expression()
            return Stmt.For(name, source, self.block(), line)
        if self.accept("return"):
            if self.accept(";"):
                return Stmt.Return(None)
            value = self.expression()
            self.expect(";")
            return Stmt.Return(value)
        if self.accept("break"):
            self.expect(";")
            return Stmt.Break
        if self.accept("continue"):
            self.expect(";")
            return Stmt.Continue
        value = self.expression()
        self.expect(";")
        return Stmt.Do(value)

    def function(self, name) -> Expr:
        self.expect("(")
        params = []
        while not self.accept(")"):
            if params:
                self.expect(",")
            params.append(self.name())
        return Expr.Func(name, params, self.block())

    def expression(self) -> Expr:
        line = self.line
        left = self.binary(1)
        if self.accept("="):
            value = self.expression()
            match left:
                case Var(name, _): return Expr.Assign(name, value, line)
                case Index(target, index, _): return Expr.SetIndex(target, index, value, line)
                case _: raise ParseError("cannot assign to this", line)
        return left

    def binary(self, min_prec) -> Expr:
        left = self.unary()
        while True:
            line = self.line
            op = self.operator()
            if PRECEDENCE.get(op, 0) < min_prec:
                return left
            self.pos += 1
            right = self.binary(PRECEDENCE[op] + 1)
            match op:
                case "and": left = Expr.And(left, right)
                case "or": left = Expr.Or(left, right)
                case _: left = Expr.Binary(op, left, right, line)

    def operator(self):
        match self.peek():
            case Op(op): return op
            case Key(op): return op
            case _: return ""

    def unary(self) -> Expr:
        line = self.line
        if self.accept("-"):
            return Expr.Neg(self.unary(), line)
        if self.accept("not"):
            return Expr.Not(self.unary())
        return self.postfix()

    def postfix(self) -> Expr:
        e = self.primary()
        while True:
            line = self.line
            if self.accept("("):
                args = []
                while not self.accept(")"):
                    if args:
                        self.expect(",")
                    args.append(self.expression())
                e = Expr.Call(e, args, line)
            elif self.accept("["):
                index = self.expression()
                self.expect("]")
                e = Expr.Index(e, index, line)
            elif self.accept("."):
                e = Expr.Index(e, Expr.Const(Value.Str(self.name())), line)
            else:
                return e

    def primary(self) -> Expr:
        line = self.line
        t = self.advance()
        match t:
            case Num(v): return Expr.Const(Value.Num(v))
            case Str(s): return Expr.Const(Value.Str(s))
            case Name(n): return Expr.Var(n, line)
            case Key("true"): return Expr.Const(Value.Bool(True))
            case Key("false"): return Expr.Const(Value.Bool(False))
            case Key("nil"): return Expr.Const(Value.Nil)
            case Key("fn"): return self.function("lambda")
            case Op("("):
                e = self.expression()
                self.expect(")")
                return e
            case Op("["):
                items = []
                while not self.accept("]"):
                    if items:
                        self.expect(",")
                    items.append(self.expression())
                return Expr.ListLit(items)
            case Op("{"):
                pairs = []
                while not self.accept("}"):
                    if pairs:
                        self.expect(",")
                    key = self.expression()
                    self.expect(":")
                    pairs.append((key, self.expression()))
                return Expr.MapLit(pairs)
            case _:
                raise ParseError(f"unexpected {show_token(t)}", line)

# ---------------------------------------------------------------- showing things

def show_token(t):
    match t:
        case Num(v): return f"number {v:g}"
        case Str(s): return f"string {s!r}"
        case Name(n): return f"name {n!r}"
        case Key(w): return repr(w)
        case Op(w): return repr(w)
        case End: return "end of input"

def show(v, quote=False):
    match v:
        case Nil: return "nil"
        case Bool(b): return "true" if b else "false"
        case Num(n): return str(int(n)) if n == int(n) and abs(n) < 1e15 else str(n)
        case Str(s): return repr(s) if quote else s
        case List(items): return "[" + ", ".join(show(x, True) for x in items) + "]"
        case Map(items): return "{" + ", ".join(f"{k}: {show(x, True)}" for k, x in items.items()) + "}"
        case Fn(f): return f"<fn {f.name}/{len(f.params)}>"
        case Native(f): return f"<native {f.name}/{f.arity}>"

def type_name(v):
    match v:
        case Nil: return "nil"
        case Bool(_): return "bool"
        case Num(_): return "number"
        case Str(_): return "string"
        case List(_): return "list"
        case Map(_): return "map"
        case Fn(_) | Native(_): return "function"

def truthy(v):
    match v:
        case Nil: return False
        case Bool(b): return b
        case Num(n): return n != 0
        case Str(s): return s != ""
        case List(items): return len(items) > 0
        case _: return True

# ---------------------------------------------------------------- the evaluator

# How a statement ended: normally, or on its way out of a loop or a function
enum Flow:
    Next
    Break
    Continue
    Return(value: Value)

class Interpreter:
    def __init__(self, write: fn(str) -> None):
        self.write = write
        self.depth = 0
        self.globals = Env({}, None)
        self.native("len", 1, lambda a: Value.Num(size(a[0])))
        self.native("str", 1, lambda a: Value.Str(show(a[0])))
        self.native("type", 1, lambda a: Value.Str(type_name(a[0])))
        self.native("push", 2, push)
        self.native("range", 2, lambda a: Value.List([Value.Num(i) for i in range(int(number(a[0])), int(number(a[1])))]))
        self.native("keys", 1, keys)
        self.native("floor", 1, lambda a: Value.Num(number(a[0]) // 1))

    def native(self, name: str, arity: int, f: fn(list[Value]) -> Value):
        self.globals.vars[name] = Value.Native(Builtin(name, arity, f))

    def run(self, src):
        program = Parser(list(tokenize(src))).program()
        self.exec_block(program, self.globals)

    def exec_block(self, stmts: list[Stmt], env: Env) -> Flow:
        for s in stmts:
            match self.exec(s, env):
                case Next: pass
                case flow: return flow
        return Flow.Next

    def exec(self, s: Stmt, env: Env) -> Flow:
        match s:
            case Let(name, value):
                env.vars[name] = self.eval(value, env)
            case Do(value):
                self.eval(value, env)
            case Print(values):
                self.write(" ".join(show(self.eval(v, env)) for v in values))
            case If(cond, then, other):
                return self.exec_block(then if truthy(self.eval(cond, env)) else other, Env({}, env))
            case While(cond, body):
                while truthy(self.eval(cond, env)):
                    match self.exec_block(body, Env({}, env)):
                        case Return(v): return Flow.Return(v)
                        case Break: break
                        case _: pass
            case For(name, source, body, line):
                for item in self.items(self.eval(source, env), line):
                    match self.exec_block(body, Env({name: item}, env)):
                        case Return(v): return Flow.Return(v)
                        case Break: break
                        case _: pass
            case Return(value):
                return Flow.Return(self.eval(value, env) if value is not None else Value.Nil)
            case Break:
                return Flow.Break
            case Continue:
                return Flow.Continue
        return Flow.Next

    def items(self, v, line):
        match v:
            case List(items): return items
            case Str(s): return [Value.Str(c) for c in s]
            case Map(items): return [Value.Str(k) for k in items]
            case _: raise EvalError(f"cannot loop over a {type_name(v)}", line)

    def eval(self, e: Expr, env: Env) -> Value:
        match e:
            case Const(v): return v
            case Var(name, line):
                v = env.lookup(name)
                if v is None:
                    raise EvalError(f"undefined variable {name!r}", line)
                return v
            case Assign(name, value, line):
                v = self.eval(value, env)
                if not env.assign(name, v):
                    raise EvalError(f"assignment to undefined variable {name!r}", line)
                return v
            case Neg(x, line):
                match self.eval(x, env):
                    case Num(n): return Value.Num(-n)
                    case v: raise EvalError(f"cannot negate a {type_name(v)}", line)
            case Not(x): return Value.Bool(not truthy(self.eval(x, env)))
            case And(l, r):
                v = self.eval(l, env)
                return self.eval(r, env) if truthy(v) else v
            case Or(l, r):
                v = self.eval(l, env)
                return v if truthy(v) else self.eval(r, env)
            case Binary(op, l, r, line): return self.binary(op, self.eval(l, env), self.eval(r, env), line)
            case Func(name, params, body): return Value.Fn(Closure(name, params, body, env))
            case ListLit(items): return Value.List([self.eval(x, env) for x in items])
            case MapLit(items): return Value.Map({show(self.eval(k, env)): self.eval(v, env) for k, v in items})
            case Index(target, index, line): return self.index(self.eval(target, env), self.eval(index, env), line)
            case SetIndex(target, index, value, line):
                t = self.eval(target, env)
                i = self.eval(index, env)
                v = self.eval(value, env)
                match (t, i):
                    case (List(items), Num(n)):
                        if not 0 <= n < len(items):
                            raise EvalError(f"index {show(i)} out of range", line)
                        items[int(n)] = v
                    case (Map(items), Str(k)): items[k] = v
                    case _: raise EvalError(f"cannot assign into a {type_name(t)}", line)
                return v
            case Call(callee, args, line):
                f = self.eval(callee, env)
                return self.call(f, [self.eval(a, env) for a in args], line)

    def index(self, target, index, line):
        match (target, index):
            case (List(items), Num(n)):
                if not 0 <= n < len(items):
                    raise EvalError(f"index {show(index)} out of range for list of {len(items)}", line)
                return items[int(n)]
            case (Str(s), Num(n)) if 0 <= n < len(s): return Value.Str(s[int(n)])
            case (Map(items), Str(k)): return items.get(k, Value.Nil)
            case _: raise EvalError(f"cannot index a {type_name(target)} with {show(index, True)}", line)

    def binary(self, op, a, b, line):
        if op == "==": return Value.Bool(a == b)
        if op == "!=": return Value.Bool(a != b)
        match (a, b):
            case (Num(x), Num(y)):
                match op:
                    case "+": return Value.Num(x + y)
                    case "-": return Value.Num(x - y)
                    case "*": return Value.Num(x * y)
                    case "/" | "%" if y == 0: raise EvalError("division by zero", line)
                    case "/": return Value.Num(x / y)
                    case "%": return Value.Num(x % y)
                    case "<": return Value.Bool(x < y)
                    case ">": return Value.Bool(x > y)
                    case "<=": return Value.Bool(x <= y)
                    case ">=": return Value.Bool(x >= y)
            case (Str(x), Str(y)):
                match op:
                    case "+": return Value.Str(x + y)
                    case "<": return Value.Bool(x < y)
                    case ">": return Value.Bool(x > y)
            case (Str(x), Num(y)) if op == "*": return Value.Str(x * int(y))
            case (List(x), List(y)) if op == "+": return Value.List(x + y)
            case _: pass
        raise EvalError(f"cannot apply {op!r} to {type_name(a)} and {type_name(b)}", line)

    def call(self, f, args, line):
        match f:
            case Fn(c):
                if len(args) != len(c.params):
                    raise EvalError(f"{c.name} takes {len(c.params)} arguments, got {len(args)}", line)
                self.depth += 1
                if self.depth > 500:
                    raise EvalError(f"recursion too deep in {c.name}", line)
                try:
                    match self.exec_block(c.body, Env(dict(zip(c.params, args)), c.env)):
                        case Return(v): return v
                        case _: return Value.Nil
                finally:
                    self.depth -= 1
            case Native(b):
                if len(args) != b.arity:
                    raise EvalError(f"{b.name} takes {b.arity} arguments, got {len(args)}", line)
                try:
                    return b.call(args)
                except TypeError as e:
                    raise EvalError(f"{b.name}: {e}", line)
            case _: raise EvalError(f"a {type_name(f)} is not callable", line)

# ---------------------------------------------------------------- built-in functions

def number(v):
    match v:
        case Num(n): return n
        case _: raise TypeError(f"expected a number, got a {type_name(v)}")
def size(v):
    match v:
        case List(items): return len(items)
        case Str(s): return len(s)
        case Map(items): return len(items)
        case _: raise TypeError(f"a {type_name(v)} has no length")
def push(args):
    match args[0]:
        case List(items): items.append(args[1])
        case v: raise TypeError(f"cannot push to a {type_name(v)}")
    return args[0]
def keys(args):
    match args[0]:
        case Map(items): return Value.List([Value.Str(k) for k in items.keys()])
        case v: raise TypeError(f"a {type_name(v)} has no keys")

# ---------------------------------------------------------------- the command line

# Runs one piece of source; returns False after an error, which it has reported.
def execute(vm, src):
    try:
        vm.run(src)
        return True
    except LangError as e:
        eprint(f"{type(e)}, {e}")
        return False

def interactive(vm):
    print("Lumen. An empty line runs what you typed, Ctrl-Z or Ctrl-D ends.")
    lines = []
    for line in sys.stdin:
        if line.strip():
            lines.append(line)
        else:
            execute(vm, "".join(lines))
            lines = []
    execute(vm, "".join(lines))

def main():
    vm = Interpreter(lambda text: print(text))
    if len(sys.argv) < 2:
        interactive(vm)
        return
    try:
        with open(sys.argv[1]) as f:
            src = f.read()
    except OSError as e:
        sys.exit(f"lumen: {e}")
    if not execute(vm, src):
        sys.exit(1)

# ---------------------------------------------------------------- tests

# What a script prints, one line per element, followed by its error if it has one.
def output(src) -> list[str]:
    out = []
    vm = Interpreter(lambda text: out.append(text))
    try: vm.run(src)
    except LangError as e: out.append(f"{type(e)}: {e}")
    return out

test "values and operators":
    assert output("print 1 + 2 * 3, 7 / 2, 7 % 4, -2 * 3, \"ab\" * 2, not 1 == 1;") == ["7 3.5 3 -6 abab false"]
    assert output("print [1, \"a\", nil], {\"k\": true}, [1, [2]] == [1, [2]], [1] + [2];") == ["[1, 'a', nil] {k: true} true [1, 2]"]
    assert output("print nil or 5, 0 and 1, len(\"café\"), type(\"a\"), type(len);") == ["5 0 4 string function"]

test "closures keep their variables":
    counter = "fn counter(step) { let n = 0; return fn() { n = n + step; return n; }; }"
    assert output(counter + "let a = counter(1); let b = counter(10); a(); a(); b(); print a(), b();") == ["3 20"]

test "control flow":
    assert output("let s = 0; for i in range(0, 10) { if i % 2 { continue; } if i > 6 { break; } s = s + i; } print s;") == ["12"]
    assert output("fn f(n) { while true { n = n + 1; if n > 5 { return n; } } } print f(0);") == ["6"]
    assert output("") == []

test "errors have a line":
    assert output("let x = 5 $ 3;") == ["LexError: line 1: unexpected character '$'"]
    assert output("print 1;\nlet x = (1 + 2;") == ["ParseError: line 2: expected ')' but found ';'"]
    assert output("let xs = [1];\nprint xs[0];\nprint xs[1];") == ["1", "EvalError: line 3: index 1 out of range for list of 1"]
    assert output("fn f(n) { return f(n + 1); }\nf(0);") == ["EvalError: line 1: recursion too deep in f"]
    assert output("print len(5);") == ["EvalError: line 1: len: a number has no length"]
