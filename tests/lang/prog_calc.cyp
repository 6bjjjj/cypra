# A small language: tokenizer, recursive-descent parser, tree-walking evaluator.
enum Tok:
    Num(v: float)
    Ident(name: str)
    Op(ch: str)
    End

enum Node:
    Const(v: float)
    Var(name: str)
    Bin(op: str, l: Node, r: Node)
    Call(name: str, args: list[Node])
    Let(name: str, value: Node)

class ParseError(Exception):
    pos: int = 0

class Lexer:
    src: str
    pos: int = 0

    def tokens(self) -> Iterator[Tok]:
        while self.pos < len(self.src):
            c = self.src[self.pos]
            if c.isspace():
                self.pos += 1
            elif c.isdigit() or c == ".":
                start = self.pos
                while self.pos < len(self.src) and (self.src[self.pos].isdigit() or self.src[self.pos] == "."):
                    self.pos += 1
                yield Tok.Num(float(self.src[start:self.pos]))
            elif c.isalpha():
                start = self.pos
                while self.pos < len(self.src) and self.src[self.pos].isalnum():
                    self.pos += 1
                yield Tok.Ident(self.src[start:self.pos])
            elif c in "+-*/()=,^":
                self.pos += 1
                yield Tok.Op(c)
            else:
                raise ParseError(f"unexpected {c!r}", pos=self.pos)
        yield Tok.End

PREC = {"+": 1, "-": 1, "*": 2, "/": 2, "^": 3}

class Parser:
    toks: list[Tok]
    i: int = 0

    def peek(self) -> Tok: return self.toks[self.i]
    def next(self) -> Tok:
        t = self.toks[self.i]
        self.i += 1
        return t
    def expect(self, ch: str):
        match self.next():
            case Op(c) if c == ch: pass
            case other: raise ParseError(f"expected {ch} but got {other}", pos=self.i)

    def statement(self) -> Node:
        match (self.toks[0], self.toks[1] if len(self.toks) > 1 else Tok.End):
            case (Ident(n), Op("=")):
                self.i = 2
                return Node.Let(n, self.expr(0))
            case _: return self.expr(0)

    def expr(self, min_prec: int) -> Node:
        left = self.atom()
        while True:
            match self.peek():
                case Op(o) if o in PREC and PREC[o] >= min_prec:
                    self.i += 1
                    right = self.expr(PREC[o] + (0 if o == "^" else 1))
                    left = Node.Bin(o, left, right)
                case _: return left

    def atom(self) -> Node:
        match self.next():
            case Num(v): return Node.Const(v)
            case Ident(n):
                match self.peek():
                    case Op("("):
                        self.i += 1
                        args: list[Node] = []
                        while self.peek() != Tok.Op(")"):
                            args.append(self.expr(0))
                            if self.peek() == Tok.Op(","): self.i += 1
                        self.expect(")")
                        return Node.Call(n, args)
                    case _: return Node.Var(n)
            case Op("-"): return Node.Bin("-", Node.Const(0), self.atom())
            case Op("("):
                e = self.expr(0)
                self.expect(")")
                return e
            case t: raise ParseError(f"unexpected {t}", pos=self.i)

class Env:
    vars: dict[str, float]
    funcs: dict[str, fn(list[float]) -> float]

    def eval(self, n: Node) -> float:
        match n:
            case Const(v): return v
            case Var(name):
                v = self.vars.get(name)
                if v is None: raise KeyError(name)
                return v
            case Let(name, e):
                v = self.eval(e)
                self.vars[name] = v
                return v
            case Call(name, args): return self.funcs[name]([self.eval(a) for a in args])
            case Bin(op, l, r):
                a = self.eval(l)
                b = self.eval(r)
                match op:
                    case "+": return a + b
                    case "-": return a - b
                    case "*": return a * b
                    case "/": return a / b
                    case _: return a ** b

env = Env({"pi": 3.14159}, {"max": lambda xs: max(xs), "sum": lambda xs: sum(xs)})
for line in ["1 + 2 * 3", "x = 2 ^ 3 ^ 2", "x / 4 - -1", "max(1, x, sum(1,2,3) * 2)", "(1 + 2) * pi", "1 / 0", "y + 1", "2 $ 3", "(1"]:
    try:
        toks = list(Lexer(line).tokens())
        print(line, "=>", env.eval(Parser(toks).statement()))
    except ParseError as e:
        print(line, "=> parse error at", e.pos, e)
    except (KeyError, ZeroDivisionError) as e:
        print(line, "=>", type(e), e)
print(Parser(list(Lexer("a*(b+1)").tokens())).statement())
