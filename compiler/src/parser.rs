//! Recursive-descent parser.
use crate::ast::*;
use crate::diag::*;
use crate::lexer::*;
use std::rc::Rc;

pub struct Parser {
    toks: Vec<Token>,
    pos: usize,
    /// Names made by `T = TypeVar("T")`: a function whose annotations use one is generic in it.
    typevars: Vec<String>,
    /// Set when a `yield` is seen; saved and restored around function bodies.
    saw_yield: bool,
    /// Statements to add after the current one.
    after: Vec<Stmt>,
    in_class: bool,
    in_trait: bool,
    in_extern: bool,
    /// What the C function says that was read last, see promises()
    promised: (bool, Vec<String>, bool),
    depth: u32,
    /// Classes defined inside of functions and classes: they move to the top level.
    lifted: Vec<Stmt>,
    /// The class whose body is being read, with its type parameters: `Self`.
    class_name: Option<(String, Vec<String>)>,
    /// Number of functions around the current statement.
    in_def: u32,
    /// The options of the @dataclass above the class that follows.
    data: Option<DataOpts>,
    /// @total_ordering stands above the class that comes next.
    ordered: bool,
    /// Classes of this file so far: after `class Flag:` the name is no longer that of the module enum.
    classes: Vec<String>,
    /// Positions of the `def` that had an `async` in front of them.
    async_defs: Vec<usize>,
}

pub fn parse_file(file: u32, text: &str) -> Res<Vec<Stmt>> {
    Parser::new(tokenize(file, text)?, 0).program()
}

fn e(kind: EK, span: Span) -> Expr {
    Expr { kind, span }
}

impl Parser {
    fn new(toks: Vec<Token>, depth: u32) -> Parser {
        // `async for` and `async with` are ordinary ones: what they call may wait anyway, see asyncio.cyp
        let mut async_defs = vec![];
        let mut out: Vec<Token> = Vec::with_capacity(toks.len());
        for (i, t) in toks.iter().enumerate() {
            if matches!(&t.tok, Tok::Name(n) if n == "async") {
                match toks.get(i + 1).map(|t| &t.tok) {
                    Some(Tok::Op("def")) => {
                        async_defs.push(out.len());
                        continue;
                    }
                    Some(Tok::Op("for" | "with")) => continue,
                    _ => {}
                }
            }
            out.push(t.clone());
        }
        Parser { toks: out, pos: 0, saw_yield: false, after: vec![], in_class: false, in_trait: false, in_extern: false, promised: (false, vec![], false), depth, lifted: vec![], class_name: None, in_def: 0, data: None, ordered: false, classes: vec![], async_defs, typevars: vec![] }
    }
    fn program(&mut self) -> Res<Vec<Stmt>> {
        let mut out = vec![];
        while !matches!(self.peek(), Tok::Eof) {
            if matches!(self.peek(), Tok::Indent) {
                return err(self.span(), "unexpected indentation");
            }
            let from = out.len();
            self.statement(&mut out)?;
            // before the statement they come from
            let lifted = std::mem::take(&mut self.lifted);
            out.splice(from..from, lifted);
        }
        Ok(out)
    }
    /// Reads generated code as if all of it stood at `span`.
    pub fn at_place(src: &str, span: Span) -> Res<Vec<Stmt>> {
        let mut toks = tokenize(span.file, src)?;
        toks.iter_mut().for_each(|t| t.span = span);
        Parser::new(toks, 0).program()
    }

    // ---------------------------------------------------------------- token helpers
    fn peek(&self) -> &Tok {
        &self.toks[self.pos].tok
    }
    fn peek_at(&self, n: usize) -> &Tok {
        &self.toks[(self.pos + n).min(self.toks.len() - 1)].tok
    }
    fn span(&self) -> Span {
        self.toks[self.pos].span
    }
    fn prev_span(&self) -> Span {
        self.toks[self.pos.saturating_sub(1)].span
    }
    fn next(&mut self) -> Token {
        let t = self.toks[self.pos].clone();
        if self.pos + 1 < self.toks.len() {
            self.pos += 1;
        }
        t
    }
    fn at(&self, op: &str) -> bool {
        matches!(self.peek(), Tok::Op(o) if *o == op)
    }
    fn op_at(&self, n: usize, op: &str) -> bool {
        matches!(self.peek_at(n), Tok::Op(o) if *o == op)
    }
    fn name_is(&self, n: usize, s: &str) -> bool {
        matches!(self.peek_at(n), Tok::Name(x) if x == s)
    }
    fn eat(&mut self, op: &str) -> bool {
        if self.at(op) {
            self.next();
            return true;
        }
        false
    }
    fn describe(&self) -> String {
        match self.peek() {
            Tok::Name(n) => format!("'{n}'"),
            Tok::Op(o) => format!("'{o}'"),
            Tok::Newline => "end of line".into(),
            Tok::Eof => "end of file".into(),
            Tok::Indent => "indentation".into(),
            Tok::Dedent => "end of block".into(),
            Tok::Int(_) | Tok::Float(_) | Tok::Imag(_) => "a number".into(),
            Tok::Str(_) | Tok::FStr(_) | Tok::Bytes(_) => "a string".into(),
        }
    }
    fn expect(&mut self, op: &str) -> Res<Span> {
        if self.at(op) {
            return Ok(self.next().span);
        }
        // Point just after the previous token when something is missing at the end of a line.
        let mut sp = self.span();
        if matches!(self.peek(), Tok::Newline | Tok::Eof) && self.pos > 0 {
            let p = self.prev_span();
            sp = Span { col: p.col + p.len, len: 1, ..p };
        }
        let mut er = Error::new(sp, format!("expected '{op}' but found {}", self.describe()));
        if op == ":" {
            er = match self.peek() {
                Tok::Op("=") => er.hint("use '==' to compare"),
                Tok::Op("{") => er.hint("blocks start with ':' and an indented body, not braces"),
                _ => er.hint("a block header ends with ':'"),
            };
        }
        Err(er)
    }
    fn ident(&mut self, what: &str) -> Res<(String, Span)> {
        match self.peek().clone() {
            Tok::Name(n) => Ok((n, self.next().span)),
            Tok::Op(k) if k.chars().all(|c| c.is_alphabetic()) => {
                err(self.span(), format!("'{k}' is a keyword and cannot be used as {what}"))
            }
            _ => err(self.span(), format!("expected {what} but found {}", self.describe())),
        }
    }
    fn end_line(&mut self) -> Res<()> {
        match self.peek() {
            Tok::Newline => {
                self.next();
                Ok(())
            }
            Tok::Eof | Tok::Dedent => Ok(()),
            _ => {
                let mut er = Error::new(self.span(), format!("unexpected {}", self.describe()));
                er = match self.peek() {
                    Tok::Op("=") => er.hint("this is not something you can assign to here"),
                    Tok::Op("{") => er.hint("blocks use ':' and indentation, not braces"),
                    Tok::Op("++") => er.hint("use 'x += 1'"),
                    Tok::Name(n) if n == "then" => er.hint("use ':'"),
                    Tok::Str(_) if matches!(&self.toks[self.pos.saturating_sub(1)].tok, Tok::Name(n) if n == "print") => {
                        er.hint("print is a function: print(\"...\")")
                    }
                    _ => er,
                };
                Err(er)
            }
        }
    }

    // ---------------------------------------------------------------- statements
    fn block(&mut self) -> Res<Vec<Stmt>> {
        self.expect(":")?;
        let mut out = vec![];
        if !matches!(self.peek(), Tok::Newline) {
            // single-line body: `if x: return 1`
            self.simple_line(&mut out)?;
            return Ok(out);
        }
        self.next();
        if !matches!(self.peek(), Tok::Indent) {
            return Err(Error::new(self.span(), "expected an indented block").hint("write 'pass' for an empty block"));
        }
        self.next();
        while !matches!(self.peek(), Tok::Dedent | Tok::Eof) {
            self.statement(&mut out)?;
        }
        if matches!(self.peek(), Tok::Dedent) {
            self.next();
        }
        Ok(out)
    }

    fn simple_line(&mut self, out: &mut Vec<Stmt>) -> Res<()> {
        loop {
            let s = self.simple_statement()?;
            out.push(s);
            if !self.eat(";") {
                break;
            }
            if matches!(self.peek(), Tok::Newline | Tok::Eof) {
                break;
            }
        }
        self.end_line()
    }

    /// `match` is only a statement when the line ends in ':' and an indented `case` follows.
    fn is_match_stmt(&self) -> bool {
        if !self.name_is(0, "match") {
            return false;
        }
        let mut i = self.pos + 1;
        while !matches!(self.toks[i].tok, Tok::Newline | Tok::Eof) {
            i += 1;
        }
        matches!(self.toks[i - 1].tok, Tok::Op(":"))
            && matches!(self.toks.get(i + 1).map(|t| &t.tok), Some(Tok::Indent))
            && matches!(self.toks.get(i + 2).map(|t| &t.tok), Some(Tok::Name(n)) if n == "case")
    }

    fn statement(&mut self, out: &mut Vec<Stmt>) -> Res<()> {
        let span = self.span();
        self.depth += 1;
        if self.depth > 150 {
            return err(span, "blocks are nested too deeply");
        }
        let r = self.statement_inner(out, span);
        out.append(&mut self.after);
        self.depth -= 1;
        r
    }

    fn statement_inner(&mut self, out: &mut Vec<Stmt>, span: Span) -> Res<()> {
        if matches!(self.peek(), Tok::Indent) {
            return Err(Error::new(span, "unexpected indentation").hint("this line is indented deeper than the block it belongs to"));
        }
        let kind = match self.peek().clone() {
            Tok::Op("if") => {
                self.next();
                self.if_rest()?
            }
            Tok::Op("while") => {
                self.next();
                let c = self.named_expr()?;
                let b = self.block()?;
                let o = if self.eat("else") { self.block()? } else { vec![] };
                SK::While(c, b, o)
            }
            Tok::Op("for") => self.for_stmt(false)?,
            Tok::Name(n) if n == "parallel" && self.op_at(1, "for") => {
                self.next();
                self.for_stmt(true)?
            }
            Tok::Op("try") => self.try_stmt()?,
            Tok::Op("with") => {
                self.next();
                let paren = self.at("(") && self.paren_with();
                if paren {
                    self.next();
                }
                let mut items = vec![];
                loop {
                    let v = self.expr()?;
                    let t = if self.eat("as") { Some(self.target_atom()?) } else { None };
                    items.push((v, t));
                    if !self.eat(",") || (paren && self.at(")")) {
                        break;
                    }
                }
                if paren {
                    self.expect(")")?;
                }
                SK::With(items, self.block()?)
            }
            Tok::Op("def") | Tok::Op("@") => match self.decorated()? {
                SK::Class(c) => return self.place_class(Rc::try_unwrap(c).unwrap(), span, out),
                k => k,
            },
            Tok::Op("class") => {
                self.next();
                let c = self.class_def(ClassKind::Class, span)?;
                return self.place_class(c, span, out);
            }
            Tok::Name(n) if matches!(self.peek_at(1), Tok::Name(_)) && matches!(n.as_str(), "struct" | "trait" | "enum") => {
                self.next();
                let k = match n.as_str() {
                    "struct" => ClassKind::Struct,
                    "trait" => ClassKind::Trait,
                    _ => ClassKind::Enum,
                };
                let c = self.class_def(k, span)?;
                return self.place_class(c, span, out);
            }
            Tok::Name(n) if n == "extern" && (self.op_at(1, "def") || matches!(self.peek_at(1), Tok::Str(_))) => self.extern_def()?,
            Tok::Name(n) if n == "test" && matches!(self.peek_at(1), Tok::Str(_)) && self.op_at(2, ":") => {
                self.next();
                let Tok::Str(name) = self.next().tok else { unreachable!() };
                let body = self.block()?;
                let f = FuncDef {
                    name: format!("test {name:?}"), tparams: vec![], params: vec![],
                    ret: Some(TypeExpr { kind: TK::Name("None".into(), vec![]), span }), body: Some(body), decorators: vec![],
                    is_gen: false, is_lambda: false, ext: None, span,
                };
                SK::Test(name, Rc::new(f))
            }
            Tok::Name(_) if self.is_match_stmt() => self.match_stmt()?,
            Tok::Op("else" | "elif" | "except" | "finally") => {
                return err(span, format!("{} without a matching statement above it", self.describe()))
            }
            _ => return self.simple_line(out),
        };
        out.push(Stmt { kind, span });
        Ok(())
    }

    /// Adds a class to the statements; one inside of a function moves to the top level.
    fn place_class(&mut self, c: ClassDef, span: Span, out: &mut Vec<Stmt>) -> Res<()> {
        let s = Stmt { kind: SK::Class(Rc::new(c)), span };
        if self.in_def > 0 { self.lifted.push(s) } else { out.push(s) }
        Ok(())
    }

    fn paren_with(&self) -> bool {
        // `with (a as x, b as y):` — look for `as` at depth 1
        let (mut d, mut i) = (0, self.pos);
        loop {
            match &self.toks[i].tok {
                Tok::Op("(" | "[" | "{") => d += 1,
                Tok::Op(")" | "]" | "}") => {
                    d -= 1;
                    if d == 0 {
                        return false;
                    }
                }
                Tok::Op("as") if d == 1 => return true,
                Tok::Newline | Tok::Eof => return false,
                _ => {}
            }
            i += 1;
        }
    }

    fn if_rest(&mut self) -> Res<SK> {
        let c = self.named_expr()?;
        let then = self.block()?;
        let sp = self.span();
        let els = if self.eat("elif") {
            vec![Stmt { kind: self.if_rest()?, span: sp }]
        } else if self.at("else") {
            self.next();
            if self.at("if") {
                return Err(Error::new(self.span(), "expected ':' after 'else'").hint("write 'elif' instead of 'else if'"));
            }
            self.block()?
        } else {
            vec![]
        };
        Ok(SK::If(c, then, els))
    }

    fn for_stmt(&mut self, parallel: bool) -> Res<SK> {
        self.expect("for")?;
        let target = self.target_list()?;
        self.expect("in")?;
        let iter = self.expr_or_tuple()?;
        let body = self.block()?;
        let orelse = if self.eat("else") { self.block()? } else { vec![] };
        Ok(SK::For { target, iter, body, orelse, parallel })
    }

    fn try_stmt(&mut self) -> Res<SK> {
        let sp = self.next().span;
        let body = self.block()?;
        let mut handlers = vec![];
        while self.at("except") {
            let span = self.next().span;
            let mut types = vec![];
            let mut name = None;
            if !self.at(":") {
                if self.eat("(") {
                    loop {
                        types.push(self.type_expr()?);
                        if !self.eat(",") || self.at(")") {
                            break;
                        }
                    }
                    self.expect(")")?;
                } else {
                    types.push(self.type_expr()?);
                    while self.eat(",") {
                        types.push(self.type_expr()?);
                    }
                }
                if self.eat("as") {
                    name = Some(self.ident("a name")?.0);
                }
            }
            handlers.push(Handler { py: false, types, name, body: self.block()?, span });
        }
        let orelse = if !handlers.is_empty() && self.eat("else") { self.block()? } else { vec![] };
        let finally = if self.eat("finally") { self.block()? } else { vec![] };
        if handlers.is_empty() && finally.is_empty() {
            return err(sp, "'try' needs at least one 'except' or 'finally' block");
        }
        Ok(SK::Try { body, handlers, orelse, finally })
    }

    fn decorated(&mut self) -> Res<SK> {
        let mut decorators: Vec<(String, Span)> = vec![];
        let mut calls: Vec<Expr> = vec![];
        let mut data = None;
        while self.at("@") {
            self.next();
            let sp = self.span();
            let x = self.postfix()?;
            use crate::sugar::dotted;
            self.end_line()?;
            let name = dotted(match &x.kind { EK::Call(f, _) => f, _ => &x });
            if matches!(name.as_deref(), Some("dataclass" | "dataclasses.dataclass")) {
                let mut d = DataOpts { eq: true, order: false, frozen: false, repr: true, by_name: false };
                if let EK::Call(_, args) = &x.kind {
                    for a in args {
                        let on = !matches!(a.value.kind, EK::Bool(false));
                        match a.name.as_deref() {
                            Some("eq") => d.eq = on,
                            Some("order") => d.order = on,
                            Some("frozen") => d.frozen = on,
                            Some("repr") => d.repr = on,
                            Some("kw_only") => d.by_name = on,
                            _ => {}
                        }
                    }
                }
                data = Some(d);
                continue;
            }
            if self.at("class") || self.at("@") {
                if matches!(name.as_deref(), Some("total_ordering" | "functools.total_ordering")) {
                    self.ordered = true;
                    continue;
                }
                // these mean nothing here: Cypra has no way to change a class
                if matches!(name.as_deref(), Some("unique" | "enum.unique" | "final" | "typing.final" | "runtime_checkable" | "typing.runtime_checkable")) {
                    continue;
                }
            }
            if let Some(d) = self.card_decorator(&x, name.as_deref())? {
                decorators.extend(d.into_iter().map(|d| (d, sp)));
                continue;
            }
            match dotted(&x) {
                Some(n) if self.in_class && matches!(n.as_str(), "cached_property" | "functools.cached_property") => decorators.push(("cached_property".into(), sp)),
                Some(n) if matches!(n.as_str(), "staticmethod" | "classmethod" | "property" | "override" | "typing.override" | "inline" | "noinline" | "abstractmethod" | "abc.abstractmethod") || n.ends_with(".setter") => {
                    decorators.push((n.trim_start_matches("abc.").trim_start_matches("typing.").to_string(), sp))
                }
                _ if matches!(&x.kind, EK::Call(f, _) if matches!(dotted(f).as_deref(), Some("wraps" | "functools.wraps"))) => {} // only copies the name
                n if self.in_class => return Err(Error::new(sp, match n {
                    Some(n) => format!("decorator '@{n}' is not supported on methods"),
                    None => "this decorator is not supported on methods".into(),
                }).hint("call the wrapper inside the method")),
                _ => calls.push(x),
            }
        }
        if let (true, false) = (self.at("def"), calls.is_empty()) {
            let nested = self.in_def > 0 && !self.in_class && calls.len() == 1;
            let mut f = self.func_def(decorators)?;
            let named = |x: &Expr| crate::sugar::dotted(match &x.kind { EK::Call(f, _) => f, _ => x });
            if nested && matches!(named(&calls[0]).as_deref(), Some("cache" | "functools.cache" | "lru_cache" | "functools.lru_cache")) {
                if let Some((table, f)) = remembering(&f)? {
                    self.after.push(f);
                    return Ok(table.kind);
                }
            }
            let (name, span) = (f.name.clone(), f.span);
            f.name = format!("{name}$raw");
            let raw = e(EK::Name(f.name.clone()), span);
            let value = calls.into_iter().rev().fold(raw, |x, d| {
                let sp = d.span;
                e(EK::Call(Box::new(d), vec![Arg { name: None, star: false, value: x }]), sp)
            });
            self.after.push(Stmt { kind: SK::Assign(vec![e(EK::Name(name), span)], value), span });
            return Ok(SK::Def(Rc::new(f)));
        }
        if let (true, Some(d)) = (self.at("class"), calls.first()) {
            return err(d.span, "classes do not support this decorator");
        }
        if self.at("def") {
            return Ok(SK::Def(Rc::new(self.func_def(decorators)?)));
        }
        if let (true, Some((_, sp))) = (self.at("class"), decorators.first()) {
            return err(*sp, "classes do not support this decorator");
        }
        let is_struct = self.name_is(0, "struct");
        if self.at("class") || is_struct {
            let span = self.next().span;
            self.data = data;
            let c = self.class_def(if is_struct { ClassKind::Struct } else { ClassKind::Class }, span)?;
            return Ok(SK::Class(Rc::new(c)));
        }
        err(self.span(), "expected 'def' after the decorator")
    }

    /// `@gpu`, `@gpu(races=True, f64=True)`, `@vertex` and `@fragment`: the function (also) runs on the graphics card. A program that has a
    /// decorator of its own with one of these names keeps it.
    fn card_decorator(&self, x: &Expr, name: Option<&str>) -> Res<Option<Vec<String>>> {
        let stage = match name {
            Some("gpu") => "gpu",
            Some("vertex" | "gpu.vertex") => "vertex",
            Some("fragment" | "gpu.fragment") => "fragment",
            _ => return Ok(None),
        };
        if self.toks.windows(2).any(|w| matches!(&w[0].tok, Tok::Op("def")) && matches!(&w[1].tok, Tok::Name(n) if n == stage)) {
            return Ok(None);
        }
        let mut out = vec![stage.to_string()];
        if let EK::Call(_, args) = &x.kind {
            for a in args {
                match (a.name.as_deref(), &a.value.kind) {
                    (Some("races" | "f64"), EK::Bool(on)) if stage == "gpu" => {
                        if *on {
                            out.push(format!("gpu:{}", a.name.as_ref().unwrap()));
                        }
                    }
                    _ => return Err(Error::new(a.value.span, format!("'@{stage}' does not understand this")).hint("the options are @gpu(races=True) and @gpu(f64=True)")),
                }
            }
        }
        Ok(Some(out))
    }

    fn type_params(&mut self) -> Res<Vec<String>> {
        let mut out = vec![];
        if self.eat("[") {
            while !self.at("]") {
                out.push(self.ident("a type parameter")?.0);
                if self.eat(":") {
                    self.type_expr()?; // bounds are documentation: bodies are checked per instantiation
                }
                if !self.eat(",") {
                    break;
                }
            }
            self.expect("]")?;
        }
        Ok(out)
    }

    fn params(&mut self, close: &str, annotated: bool) -> Res<Vec<Param>> {
        let mut out: Vec<Param> = vec![];
        let mut named = false;
        while !self.at(close) {
            let star = self.eat("*");
            if star && self.at(",") {
                self.next();
                named = true;
                continue;
            }
            if self.at("**") {
                self.next();
                let (name, span) = self.ident("a parameter name")?;
                let ty = if annotated && self.eat(":") { Some(self.type_expr()?).filter(|t| !vague(t, true)) } else { None };
                out.push(Param { name, ty, default: None, star: true, only: 3, span });
                self.eat(",");
                if !self.at(close) {
                    return err(self.span(), "no parameter can follow the '**' parameter");
                }
                break;
            }
            if self.at("/") {
                self.next();
                self.eat(",");
                out.iter_mut().for_each(|p| p.only = 1);
                continue;
            }
            let (name, span) = self.ident("a parameter name")?;
            if out.iter().any(|p| p.name == name) {
                return err(span, format!("duplicate parameter '{name}'"));
            }
            let ty = if annotated && self.eat(":") { Some(self.type_expr()?).filter(|t| !vague(t, true)) } else { None };
            let default = if self.eat("=") { Some(self.expr()?) } else { None };
            if default.is_none() && !star && out.last().is_some_and(|p| p.default.is_some()) && !out.iter().any(|p| p.star) && !named {
                return err(span, format!("parameter '{name}' without a default follows one with a default"));
            }
            out.push(Param { name, ty, default, star, only: if named { 2 } else { 0 }, span });
            if !self.eat(",") {
                break;
            }
        }
        // parameters after *args can only be passed by name
        if let Some(p) = out.iter().filter(|p| p.star && p.only != 3).nth(1) {
            return err(p.span, "only one *parameter is allowed");
        }
        Ok(out)
    }

    fn func_def(&mut self, decorators: Vec<(String, Span)>) -> Res<FuncDef> {
        let is_async = self.async_defs.contains(&self.pos);
        self.expect("def")?;
        self.in_class = false;
        let in_trait = std::mem::replace(&mut self.in_trait, false);
        let (name, span) = self.ident("a function name")?;
        let tparams = self.type_params()?;
        self.expect("(")?;
        let params = self.params(")", true)?;
        self.expect(")")?;
        let ret = if self.eat("->") { Some(self.type_expr()?).filter(|t| !vague(t, false)) } else { None };
        if self.in_extern {
            self.promises(&params)?;
        }
        let saved = std::mem::replace(&mut self.saw_yield, false);
        let body = if self.at(":") {
            let dots = self.op_at(1, "...") && matches!(self.peek_at(2), Tok::Newline);
            self.in_def += 1;
            let b = self.block();
            self.in_def -= 1;
            let b = b?;
            // in a trait '...' means that there is no body
            if dots && in_trait { None } else { Some(b) }
        } else {
            if matches!(self.peek(), Tok::Newline) && matches!(self.peek_at(1), Tok::Indent) {
                self.expect(":")?;
            }
            self.end_line()?;
            None
        };
        let is_gen = std::mem::replace(&mut self.saw_yield, saved);
        let mut tparams = tparams;
        if !self.typevars.is_empty() {
            fn names(t: &TypeExpr, out: &mut dyn FnMut(&str)) {
                match &t.kind {
                    TK::Name(n, v) => { out(n); v.iter().for_each(|x| names(x, out)); }
                    TK::Opt(x) => names(x, out),
                    TK::Fn(v, r) => { v.iter().for_each(|x| names(x, out)); names(r, out); }
                    TK::Tuple(v) => v.iter().for_each(|x| names(x, out)),
                }
            }
            let of_class = self.class_name.as_ref().map(|c| c.1.clone()).unwrap_or_default();
            params.iter().filter_map(|p| p.ty.as_ref()).chain(&ret).for_each(|t| names(t, &mut |n| {
                if self.typevars.iter().any(|v| v == n) && !of_class.iter().chain(&tparams).any(|v| v == n) {
                    tparams.push(n.to_string());
                }
            }));
        }
        let f = FuncDef { name, tparams, params, ret, body, decorators, is_gen, is_lambda: false, ext: None, span };
        // the methods of `async with` and `async for` are called like those of `with` and `for`
        Ok(match f.name.as_str() {
            "__aenter__" => FuncDef { name: "__enter__".into(), ..f },
            "__aexit__" => FuncDef { name: "__exit__".into(), ..f },
            "__aiter__" => FuncDef { name: "__iter__".into(), ..f },
            "__anext__" => FuncDef { name: "__next__".into(), ..f },
            _ if is_async && !f.is_gen && f.body.is_some() => coroutine(f),
            _ => f,
        })
    }

    /// What the declaration of a C function says about threads: `at_exit`, `threadsafe`, or `threadsafe changes a, b`
    fn promises(&mut self, params: &[Param]) -> Res<()> {
        self.promised = (false, vec![], false);
        if self.name_is(0, "at_exit") {
            self.next();
            self.promised.2 = true;
        }
        if self.name_is(0, "changes") {
            return Err(Error::new(self.span(), "'changes' belongs after 'threadsafe'").hint("extern def f(a: ptr, n: int) threadsafe changes a"));
        }
        if !self.name_is(0, "threadsafe") {
            return Ok(());
        }
        self.next();
        self.promised.0 = true;
        if !self.name_is(0, "changes") {
            return Ok(());
        }
        self.next();
        loop {
            let (name, sp) = self.ident("the name of a parameter")?;
            if !params.iter().any(|p| p.name == name) {
                return err(sp, format!("'{name}' is no parameter of this function"));
            }
            self.promised.1.push(name);
            if !self.eat(",") {
                return Ok(());
            }
        }
    }

    fn extern_def(&mut self) -> Res<SK> {
        self.next();
        let mut info = ExternInfo::default();
        if let Tok::Str(s) = self.peek().clone() {
            self.next();
            info.header = Some(s);
        }
        if self.name_is(0, "link") {
            self.next();
            let sp = self.span();
            let Tok::Str(s) = self.next().tok else { return err(sp, "expected a library name string after 'link'") };
            info.link = Some(s);
        }
        self.in_extern = true;
        let f = self.func_def(vec![]);
        self.in_extern = false;
        let mut f = f?;
        (info.threadsafe, info.changes, info.at_exit) = std::mem::take(&mut self.promised);
        if f.body.is_some() {
            return err(f.span, "extern functions have no body");
        }
        for p in &f.params {
            if p.ty.is_none() {
                return err(p.span, "extern parameters need a type");
            }
        }
        f.ext = Some(info);
        Ok(SK::Def(Rc::new(f)))
    }

    fn class_def(&mut self, kind: ClassKind, _start: Span) -> Res<ClassDef> {
        let (name, span) = self.ident("a class name")?;
        let tparams = self.type_params()?;
        let mut bases = vec![];
        if self.eat("(") {
            while !self.at(")") {
                bases.push(self.type_expr()?);
                if !self.eat(",") {
                    break;
                }
            }
            self.expect(")")?;
        }
        let mut c = ClassDef { tparams, bases, ..ClassDef::empty(name, kind, span) };
        c.data = self.data.take();
        let ordered = std::mem::take(&mut self.ordered);
        let own = |b: &&TypeExpr| matches!(&b.kind, TK::Name(n, _) if self.classes.contains(n));
        let python_enum = c.bases.iter().filter(|b| !own(b)).find_map(|b| crate::sugar::is_enum_base(b)).map(|b| b.to_string());
        self.classes.push(c.name.clone());
        let named = c.bases.iter().any(|b| matches!(&b.kind, TK::Name(n, _) if matches!(n.as_str(), "NamedTuple" | "typing.NamedTuple")));
        // class Kind(str, Enum): the members are texts themselves
        let mixed = c.bases.iter().any(|b| matches!(&b.kind, TK::Name(n, _) if matches!(n.as_str(), "str" | "int" | "float")));
        if python_enum.is_some() {
            c.kind = ClassKind::Enum;
            c.bases.clear();
        }
        if named {
            c.bases.clear();
        }
        // class Protocol: a trait; class Stack(Generic[T]): class Stack[T]
        for i in (0..c.bases.len()).rev() {
            if let TK::Name(n, a) = &c.bases[i].kind {
                let generic = matches!(n.as_str(), "Generic" | "typing.Generic");
                let protocol = matches!(n.as_str(), "Protocol" | "typing.Protocol");
                if generic || protocol {
                    c.tparams.extend(a.iter().filter_map(|t| if let TK::Name(n, _) = &t.kind { Some(n.clone()) } else { None }));
                    if protocol {
                        c.kind = ClassKind::Trait;
                    }
                    c.bases.remove(i);
                }
            }
        }
        let outer = self.class_name.replace((c.name.clone(), c.tparams.clone()));
        let r = self.class_body(&mut c, python_enum.is_some());
        self.class_name = outer;
        r?;
        if let Some(b) = python_enum {
            crate::sugar::finish_enum(&mut c, &b, mixed)?;
        }
        if named {
            // `SIZE = 3` in the body belongs to the class: fields have a type
            c.fields.iter_mut().filter(|f| !f.typed).for_each(|f| f.shared = true);
            crate::sugar::finish_named(&mut c);
        }
        crate::sugar::finish_data(&mut c);
        if ordered {
            crate::sugar::finish_order(&mut c);
        }
        Ok(c)
    }

    fn class_body(&mut self, c: &mut ClassDef, python_enum: bool) -> Res<()> {
        self.expect(":")?;
        if !matches!(self.peek(), Tok::Newline) {
            if self.eat("pass") || self.eat("...") {
                return self.end_line();
            }
            return self.class_item(c, python_enum);
        }
        self.next();
        if !matches!(self.peek(), Tok::Indent) {
            return Err(Error::new(self.span(), "expected an indented block").hint("write 'pass' for an empty body"));
        }
        self.next();
        if let Tok::Str(s) = self.peek() {
            c.doc = Some(s.clone());
        }
        while !matches!(self.peek(), Tok::Dedent | Tok::Eof) {
            self.class_item(c, python_enum)?;
        }
        if matches!(self.peek(), Tok::Dedent) {
            self.next();
        }
        Ok(())
    }

    fn class_item(&mut self, c: &mut ClassDef, python_enum: bool) -> Res<()> {
        let sp = self.span();
        if python_enum && matches!(self.peek(), Tok::Name(_)) && !self.op_at(1, ":") {
            // RED = 1, or RED, GREEN = 1, 2
            let mut names = vec![self.ident("a member")?];
            while self.eat(",") {
                names.push(self.ident("a member")?);
            }
            self.expect("=")?;
            let v = self.expr_or_tuple()?;
            self.end_line()?;
            let vals = match (names.len(), v.kind) {
                (1, k) => vec![Expr { kind: k, span: v.span }],
                (n, EK::Tuple(v)) if v.len() == n => v,
                _ => return err(v.span, "expected one value for each member"),
            };
            for ((n, s), x) in names.into_iter().zip(vals) {
                if n.starts_with("_") {
                    continue;
                }
                if c.variants.iter().any(|v| v.name == n) {
                    return err(s, format!("'{n}' is defined twice in this enum"));
                }
                c.variants.push(Variant { name: n, fields: vec![], span: s });
                c.values.push(x);
            }
            return Ok(());
        }
        if matches!(self.peek(), Tok::Op("class")) || (self.at("@") && self.nested_class()) {
            // a class inside of a class: Outer.Inner
            let span = self.span();
            let k = if self.at("@") { self.decorated()? } else {
                self.next();
                SK::Class(Rc::new(self.class_def(ClassKind::Class, span)?))
            };
            let SK::Class(inner) = k else { return err(span, "expected a class") };
            let mut inner = Rc::try_unwrap(inner).unwrap();
            inner.name = format!("{}.{}", c.name, inner.name);
            self.lifted.push(Stmt { kind: SK::Class(Rc::new(inner)), span });
            return Ok(());
        }
        match self.peek().clone() {
            Tok::Op("pass" | "...") => {
                self.next();
                self.end_line()
            }
            Tok::Str(_) => {
                self.next();
                self.end_line()
            }
            Tok::Op("def" | "@") => {
                self.in_class = true;
                self.in_trait = c.kind == ClassKind::Trait;
                let f = self.decorated();
                self.in_class = false;
                self.in_trait = false;
                let SK::Def(f) = f? else { return err(sp, "expected a method") };
                // an abstract method that does nothing has no body
                let empty = f.has_decorator("abstractmethod") && f.body.iter().flatten().all(|s| match &s.kind {
                    SK::Pass | SK::Expr(Expr { kind: EK::Str(_), .. }) => true,
                    SK::Raise(Some(x)) => matches!(&x.kind, EK::Name(n) if n == "NotImplementedError") || matches!(&x.kind, EK::Call(f, _) if matches!(&f.kind, EK::Name(n) if n == "NotImplementedError")),
                    _ => false,
                });
                let f = if empty { Rc::new(FuncDef { body: None, ..(*f).clone() }) } else { f };
                let f = if f.params.iter().any(|p| p.default.is_some()) && !c.fields.is_empty() {
                    let mut g = (*f).clone();
                    g.params.iter_mut().filter_map(|p| p.default.as_mut()).for_each(|d| crate::sugar::class_scope(d, c));
                    Rc::new(g)
                } else {
                    f
                };
                let f = if f.has_decorator("classmethod") {
                    // a static method that knows its class as a type parameter
                    let mut g = (*f).clone();
                    let Some(p) = g.params.first().cloned() else { return err(f.span, format!("class method '{}' needs a 'cls' parameter", f.name)) };
                    g.params.remove(0);
                    g.decorators.retain(|d| d.0 != "classmethod");
                    g.decorators.push(("staticmethod".into(), f.span));
                    g.decorators.push((format!("cls:{}", p.name), f.span));
                    Rc::new(g)
                } else {
                    f
                };
                let f = if f.has_decorator("cached_property") { crate::sugar::cached_property(c, f) } else { f };
                for (d, at) in &f.decorators {
                    let e = match d.as_str() {
                        "staticmethod" | "property" | "override" | "inline" | "noinline" | "abstractmethod" => continue,
                        _ if d.starts_with("cls:") => continue,
                        _ if d == "gpu" || d.starts_with("gpu:") => continue,
                        _ if d.ends_with(".setter") => continue,
                        _ => Error::new(*at, format!("decorator '@{d}' is not supported on methods")),
                    };
                    return Err(e);
                }
                let setter = f.decorators.iter().any(|d| d.0.ends_with(".setter"));
                let f = if setter { Rc::new(FuncDef { name: format!("{}.setter", f.name), ..(*f).clone() }) } else { f };
                if c.methods.iter().any(|m| m.name == f.name) {
                    return Err(Error::new(f.span, format!("'{}' is defined twice in this class", f.name))
                        .hint("Cypra has no overloading; use default values or generics"));
                }
                if !f.has_decorator("staticmethod") && f.params.first().is_none_or(|p| p.name != "self") {
                    return Err(Error::new(f.span, format!("method '{}' needs a 'self' parameter", f.name)).hint(format!("write 'def {}(self{})', or mark it with @staticmethod", f.name, if f.params.is_empty() { "" } else { ", ..." })));
                }
                c.methods.push(f);
                Ok(())
            }
            Tok::Name(n) if c.kind == ClassKind::Enum && !self.op_at(1, ":") => {
                loop {
                    let (vn, vs) = self.ident("a variant name")?;
                    let mut fields = vec![];
                    if self.eat("(") {
                        while !self.at(")") {
                            let named = matches!(self.peek(), Tok::Name(_)) && self.op_at(1, ":");
                            let fname = if named {
                                let f = self.ident("a field name")?.0;
                                self.next();
                                f
                            } else {
                                format!("_{}", fields.len())
                            };
                            fields.push((fname, self.type_expr()?));
                            if !self.eat(",") {
                                break;
                            }
                        }
                        self.expect(")")?;
                    }
                    if self.at("=") {
                        return Err(Error::new(self.span(), "enum variants have no explicit values")
                            .hint("add a method with a 'match' that returns the value"));
                    }
                    if c.variants.iter().any(|v| v.name == vn) {
                        return err(vs, format!("duplicate variant '{vn}'"));
                    }
                    c.variants.push(Variant { name: vn, fields, span: vs });
                    if !self.eat(",") && !self.eat(";") {
                        break;
                    }
                    if matches!(self.peek(), Tok::Newline) {
                        break;
                    }
                }
                let _ = n;
                self.end_line()
            }
            Tok::Name(_) => {
                let (name, span) = self.ident("a field name")?;
                let mut names = vec![(name, span)];
                while self.eat(",") {
                    names.push(self.ident("a field name")?);
                }
                let mut ty = if self.eat(":") { Some(self.type_expr()?) } else { None };
                let mut default = if self.eat("=") { Some(self.expr_or_tuple()?) } else { None };
                while self.at("=") {
                    // a = b = 0
                    self.next();
                    let Some(Expr { kind: EK::Name(n), span }) = default else { return err(span, "expected a field name") };
                    names.push((n, span));
                    default = Some(self.expr_or_tuple()?);
                }
                self.end_line()?;
                let (name, span) = names[0].clone();
                if ty.is_none() && default.is_none() {
                    return Err(Error::new(span, format!("field '{name}' needs a type")).hint(format!("write '{name}: int'")));
                }
                if name == "__slots__" || name == "__match_args__" {
                    return Ok(());
                }
                if let Some(Expr { kind: EK::Name(m), .. }) = &default {
                    // __radd__ = __add__
                    if let Some(f) = c.methods.iter().find(|f| f.name == *m).cloned() {
                        c.methods.push(Rc::new(FuncDef { name, ..(*f).clone() }));
                        return Ok(());
                    }
                }
                let mut shared = false;
                if let Some(TypeExpr { kind: TK::Name(n, a), .. }) = &ty {
                    if matches!(n.as_str(), "ClassVar" | "typing.ClassVar") {
                        shared = true;
                        ty = a.first().cloned();
                    } else if matches!(n.as_str(), "Final" | "typing.Final" | "InitVar") {
                        ty = a.first().cloned();
                    }
                }
                let typed = ty.is_some();
                let ty = ty.filter(|t| !vague(t, false));
                let several = names.len();
                let vals: Vec<Option<Expr>> = match default {
                    Some(Expr { kind: EK::Tuple(v), .. }) if several > 1 && v.len() == several => v.into_iter().map(Some).collect(),
                    d => vec![d; several],
                };
                for ((name, span), mut default) in names.into_iter().zip(vals) {
                    if c.fields.iter().any(|f| f.name == name) {
                        return err(span, format!("duplicate field '{name}'"));
                    }
                    if let Some(d) = &mut default {
                        crate::sugar::class_scope(d, c);
                    }
                    let mut f = Field { name, ty: ty.clone(), default, span, opts: FieldOpts::default(), shared, typed };
                    crate::sugar::data_field(&mut f);
                    if let Some(d) = &c.data {
                        f.opts.by_name |= d.by_name;
                        // without a type it is no field of a dataclass
                        if !typed {
                            f.opts = FieldOpts { init: false, repr: false, compare: false, by_name: false, each: f.opts.each };
                        }
                        if !d.repr {
                            f.opts.repr = false;
                        }
                    }
                    c.fields.push(f);
                }
                Ok(())
            }
            _ => err(sp, format!("expected a field or method but found {}", self.describe())),
        }
    }

    /// Do the decorators here belong to a class?
    fn nested_class(&self) -> bool {
        let mut i = self.pos;
        while matches!(self.toks[i].tok, Tok::Op("@")) {
            while !matches!(self.toks[i].tok, Tok::Newline | Tok::Eof) {
                i += 1;
            }
            i += 1;
        }
        matches!(self.toks.get(i).map(|t| &t.tok), Some(Tok::Op("class")))
    }

    fn match_stmt(&mut self) -> Res<SK> {
        self.next();
        let subject = self.expr_or_tuple()?;
        self.expect(":")?;
        self.next(); // newline
        self.next(); // indent
        let mut cases = vec![];
        while !matches!(self.peek(), Tok::Dedent | Tok::Eof) {
            if !self.name_is(0, "case") {
                return err(self.span(), format!("expected 'case' but found {}", self.describe()));
            }
            self.next();
            let sp = self.span();
            let mut pat = self.pattern()?;
            if self.at(",") {
                let mut items = vec![pat];
                while self.eat(",") {
                    if self.at(":") || self.at("if") {
                        break;
                    }
                    items.push(self.pattern()?);
                }
                pat = Pat { kind: PK::Tuple(items), span: sp };
            }
            let guard = if self.eat("if") { Some(self.named_expr()?) } else { None };
            let body = self.block()?;
            cases.push(Case { pat, guard, body });
        }
        if matches!(self.peek(), Tok::Dedent) {
            self.next();
        }
        Ok(SK::Match(subject, cases))
    }

    fn pattern(&mut self) -> Res<Pat> {
        let span = self.span();
        let mut p = self.pattern_atom()?;
        if self.at("|") {
            let mut alts = vec![p];
            while self.eat("|") {
                alts.push(self.pattern_atom()?);
            }
            p = Pat { kind: PK::Or(alts), span };
        }
        if self.eat("as") {
            let (n, _) = self.ident("a name")?;
            p = Pat { kind: PK::As(Box::new(p), n), span };
        }
        Ok(p)
    }

    fn pattern_atom(&mut self) -> Res<Pat> {
        let span = self.span();
        let kind = match self.peek().clone() {
            Tok::Name(n) => {
                self.next();
                let mut path = n;
                let mut dotted = false;
                while self.eat(".") {
                    dotted = true;
                    path = format!("{path}.{}", self.ident("a name")?.0);
                }
                if self.eat("(") {
                    let mut args = vec![];
                    while !self.at(")") {
                        let name = if matches!(self.peek(), Tok::Name(_)) && self.op_at(1, "=") {
                            let n = self.ident("a name")?.0;
                            self.next();
                            Some(n)
                        } else {
                            None
                        };
                        args.push((name, self.pattern()?));
                        if !self.eat(",") {
                            break;
                        }
                    }
                    self.expect(")")?;
                    PK::Ctor { path, args, parens: true }
                } else if dotted {
                    PK::Ctor { path, args: vec![], parens: false }
                } else if path == "_" {
                    PK::Wild
                } else {
                    PK::Name(path)
                }
            }
            Tok::Op("(") => {
                self.next();
                let mut items = vec![];
                let mut comma = false;
                while !self.at(")") {
                    items.push(self.pattern()?);
                    if !self.eat(",") {
                        break;
                    }
                    comma = true;
                }
                self.expect(")")?;
                if items.len() == 1 && !comma {
                    return Ok(items.pop().unwrap());
                }
                PK::Tuple(items)
            }
            Tok::Op("[") => {
                self.next();
                let mut items = vec![];
                let mut star = None;
                while !self.at("]") {
                    if self.eat("*") {
                        if star.is_some() {
                            return err(span, "only one *name is allowed in a list pattern");
                        }
                        let (n, _) = self.ident("a name")?;
                        star = Some((items.len(), if n == "_" { None } else { Some(n) }));
                    } else {
                        items.push(self.pattern()?);
                    }
                    if !self.eat(",") {
                        break;
                    }
                }
                self.expect("]")?;
                PK::List(items, star)
            }
            Tok::Op("-") | Tok::Int(_) | Tok::Float(_) | Tok::Str(_) | Tok::Op("True" | "False" | "None") => PK::Lit(self.unary()?),
            _ => return err(span, format!("expected a pattern but found {}", self.describe())),
        };
        Ok(Pat { kind, span })
    }

    fn dotted(&mut self) -> Res<String> {
        let mut s = String::new();
        while self.eat(".") {} // relative imports resolve from the file's directory anyway
        s.push_str(&self.ident("a module name")?.0);
        while self.eat(".") {
            s.push('.');
            s.push_str(&self.ident("a module name")?.0);
        }
        Ok(s)
    }

    fn simple_statement(&mut self) -> Res<Stmt> {
        let span = self.span();
        let kind = match self.peek().clone() {
            Tok::Op("pass") => {
                self.next();
                SK::Pass
            }
            Tok::Op("...") if matches!(self.peek_at(1), Tok::Newline | Tok::Eof | Tok::Dedent | Tok::Op(";")) => {
                self.next();
                SK::Pass
            }
            Tok::Op("break") => {
                self.next();
                SK::Break
            }
            Tok::Op("continue") => {
                self.next();
                SK::Continue
            }
            Tok::Op("return") => {
                self.next();
                SK::Return(if self.line_done() { None } else { Some(self.expr_or_tuple()?) })
            }
            Tok::Op("raise") => {
                self.next();
                let v = if self.line_done() { None } else { Some(self.expr()?) };
                if self.eat("from") {
                    self.expr()?;
                }
                SK::Raise(v)
            }
            Tok::Op("assert") => {
                self.next();
                let c = self.expr()?;
                SK::Assert(c, if self.eat(",") { Some(self.expr()?) } else { None })
            }
            Tok::Op("del") => {
                self.next();
                let mut v = vec![self.postfix()?];
                while self.eat(",") {
                    v.push(self.postfix()?);
                }
                SK::Del(v)
            }
            Tok::Op(k @ ("global" | "nonlocal")) => {
                self.next();
                let mut v = vec![self.ident("a variable name")?.0];
                while self.eat(",") {
                    v.push(self.ident("a variable name")?.0);
                }
                if k == "global" { SK::Global(v) } else { SK::Nonlocal(v) }
            }
            Tok::Op("yield") => {
                self.next();
                self.saw_yield = true;
                if self.eat("from") {
                    SK::YieldFrom(self.expr()?)
                } else {
                    SK::Yield(if self.line_done() { None } else { Some(self.expr_or_tuple()?) })
                }
            }
            Tok::Op("import") => {
                self.next();
                let mut v = vec![];
                loop {
                    let m = self.dotted()?;
                    let a = if self.eat("as") { Some(self.ident("a name")?.0) } else { None };
                    v.push((m, a));
                    if !self.eat(",") {
                        break;
                    }
                }
                if v.iter().any(|(m, _)| m == "python" || m.starts_with("python.")) {
                    let mut names = vec![];
                    for (m, a) in v {
                        match (m.strip_prefix("python."), a) {
                            (Some(p), Some(a)) => names.push((p.to_string(), a)),
                            (Some(p), None) => {
                                let (last, from) = (p.rsplit('.').next().unwrap(), m[..m.len() - p.rsplit('.').next().unwrap().len() - 1].to_string());
                                return Err(Error::new(span, "a Python module needs a name here").hint(format!("write 'from {from} import {last}', or 'import {m} as {last}'")));
                            }
                            (None, _) if m == "python" => return Err(Error::new(span, "'python' is not a module of its own").hint("import what you need from it: from python import numpy as np")),
                            _ => return Err(Error::new(span, "import Python modules on a line of their own")),
                        }
                    }
                    return Ok(Stmt { kind: python_import(names, span), span });
                }
                SK::Import(v)
            }
            Tok::Op("from") => {
                self.next();
                let m = self.dotted()?;
                self.expect("import")?;
                let paren = self.eat("(");
                let mut v = vec![];
                if self.eat("*") {
                    v.push(("*".to_string(), None));
                } else {
                    while matches!(self.peek(), Tok::Name(_)) {
                        let n = self.ident("a name")?.0;
                        let a = if self.eat("as") { Some(self.ident("a name")?.0) } else { None };
                        v.push((n, a));
                        if !self.eat(",") {
                            break;
                        }
                    }
                    if v.is_empty() {
                        return err(self.span(), "expected a name to import");
                    }
                }
                if paren {
                    self.expect(")")?;
                }
                if m == "python" || m.starts_with("python.") {
                    if v[0].0 == "*" {
                        return Err(Error::new(span, "'*' cannot be imported from Python").hint("name what you need: from python import numpy as np"));
                    }
                    let base = m.strip_prefix("python.").map(|b| format!("{b}.")).unwrap_or_default();
                    let names = v.into_iter().map(|(n, a)| (format!("{base}{n}"), a.unwrap_or(n))).collect();
                    return Ok(Stmt { kind: python_import(names, span), span });
                }
                SK::FromImport(m, v)
            }
            Tok::Name(n) if n == "type" && matches!(self.peek_at(1), Tok::Name(_)) && (self.op_at(2, "=") || self.op_at(2, "[")) => {
                self.next();
                let (name, _) = self.ident("a type name")?;
                let tp = self.type_params()?;
                self.expect("=")?;
                SK::TypeAlias(name, tp, self.type_expr()?)
            }
            _ => return self.expr_statement(),
        };
        Ok(Stmt { kind, span })
    }

    fn line_done(&self) -> bool {
        matches!(self.peek(), Tok::Newline | Tok::Eof | Tok::Dedent | Tok::Op(";"))
    }

    fn expr_statement(&mut self) -> Res<Stmt> {
        let span = self.span();
        let first = self.star_expr_or_tuple()?;
        if self.at(":") {
            // annotated declaration
            if !matches!(first.kind, EK::Name(_) | EK::Attr(..)) {
                return err(self.span(), "unexpected ':'");
            }
            self.next();
            let ty = self.type_expr()?;
            if let (EK::Name(n), TK::Name(a, _), true) = (&first.kind, &ty.kind, self.at("=") && self.in_def == 0) {
                if matches!(a.as_str(), "TypeAlias" | "typing.TypeAlias") {
                    let (n, from) = (n.clone(), self.pos);
                    self.next();
                    match self.type_expr() {
                        Ok(t) if self.line_done() => return Ok(Stmt { kind: SK::TypeAlias(n, vec![], t), span }),
                        _ => self.pos = from,
                    }
                }
            }
            let v = if self.eat("=") { Some(self.expr_or_tuple()?) } else { None };
            let final_only = matches!(&ty.kind, TK::Name(n, a) if a.is_empty() && matches!(n.as_str(), "Final" | "typing.Final" | "TypeAlias" | "typing.TypeAlias"));
            if vague(&ty, false) || final_only {
                // nothing that the compiler could not find out
                return Ok(Stmt { kind: match v { Some(v) => SK::Assign(vec![first], v), None => SK::Pass }, span });
            }
            return Ok(Stmt { kind: SK::AnnAssign(first, ty, v), span });
        }
        const AUG: &[(&str, BinOp)] = &[
            ("+=", BinOp::Add), ("-=", BinOp::Sub), ("*=", BinOp::Mul), ("/=", BinOp::Div), ("//=", BinOp::FloorDiv),
            ("%=", BinOp::Mod), ("**=", BinOp::Pow), ("&=", BinOp::And), ("|=", BinOp::Or), ("^=", BinOp::Xor),
            ("<<=", BinOp::Shl), (">>=", BinOp::Shr), ("+%=", BinOp::WAdd), ("-%=", BinOp::WSub), ("*%=", BinOp::WMul),
            ("@=", BinOp::MatMul),
        ];
        if let Tok::Op(o) = self.peek() {
            if let Some((_, b)) = AUG.iter().find(|(s, _)| s == o) {
                let b = *b;
                self.next();
                self.check_target(&first, false)?;
                let v = self.expr_or_tuple()?;
                return Ok(Stmt { kind: SK::AugAssign(first, b, v), span });
            }
        }
        if let (true, EK::Name(n), Tok::Name(t)) = (self.at("=") && self.op_at(2, "["), &first.kind, self.peek_at(1)) {
            // Matrix = list[list[int]]: a name for a type
            let known = matches!(t.strip_prefix("typing.").unwrap_or(t), "list" | "dict" | "set" | "tuple" | "frozenset" | "List" | "Dict" | "Set" | "Tuple" | "FrozenSet" | "Callable" | "Optional" | "Union" | "Iterable" | "Iterator" | "Sequence" | "Mapping");
            if known && self.in_def == 0 {
                let (n, from) = (n.clone(), self.pos);
                self.next();
                match self.type_expr() {
                    Ok(t) if self.line_done() => return Ok(Stmt { kind: SK::TypeAlias(n, vec![], t), span }),
                    _ => self.pos = from,
                }
            }
        }
        if self.at("=") {
            let mut targets = vec![first];
            while self.eat("=") {
                targets.push(self.star_expr_or_tuple()?);
            }
            let value = targets.pop().unwrap();
            for t in &targets {
                self.check_target(t, true)?;
            }
            if let ([Expr { kind: EK::Name(n), .. }], EK::Call(f, _)) = (&targets[..], &value.kind) {
                if crate::sugar::dotted(f).is_some_and(|f| matches!(f.as_str(), "TypeVar" | "typing.TypeVar")) {
                    self.typevars.push(n.clone());
                    return Ok(Stmt { kind: SK::Pass, span });
                }
            }
            if let [t] = &targets[..] {
                if let Some(c) = crate::sugar::namedtuple(t, &value)? {
                    let s = Stmt { kind: SK::Class(Rc::new(c)), span };
                    if self.in_def > 0 {
                        self.lifted.push(s);
                        return Ok(Stmt { kind: SK::Pass, span });
                    }
                    return Ok(s);
                }
            }
            return Ok(Stmt { kind: SK::Assign(targets, value), span });
        }
        if self.at("+") && self.op_at(1, "+") || (self.at("-") && self.op_at(1, "-")) {
            return Err(Error::new(self.span(), "Cypra has no ++ or --").hint("use 'x += 1'"));
        }
        Ok(Stmt { kind: SK::Expr(first), span })
    }

    fn check_target(&self, t: &Expr, allow_tuple: bool) -> Res<()> {
        match &t.kind {
            EK::Name(_) | EK::Attr(..) | EK::Index(..) | EK::Slice(..) => Ok(()),
            EK::Star(x) if allow_tuple => self.check_target(x, false),
            EK::Tuple(v) | EK::List(v) if allow_tuple => {
                for x in v {
                    self.check_target(x, true)?;
                }
                if v.iter().filter(|x| matches!(x.kind, EK::Star(_))).count() > 1 {
                    return err(t.span, "only one starred target is allowed");
                }
                Ok(())
            }
            EK::Un(UnOp::Pos, _) => Err(Error::new(t.span, "Cypra has no ++").hint("use 'x += 1'")),
            _ => err(t.span, "cannot assign to this expression"),
        }
    }

    // ---------------------------------------------------------------- targets
    fn target_atom(&mut self) -> Res<Expr> {
        let sp = self.span();
        if self.eat("*") {
            let t = self.target_atom()?;
            return Ok(e(EK::Star(Box::new(t)), sp));
        }
        if !self.bracket_goes_on() && (self.eat("(") || self.eat("[")) {
            let close = if matches!(self.toks[self.pos - 1].tok, Tok::Op("(")) { ")" } else { "]" };
            let t = self.target_list()?;
            self.expect(close)?;
            return Ok(t);
        }
        let t = self.postfix()?;
        self.check_target(&t, true)?;
        Ok(t)
    }
    /// `(a if b else c).x`, `(xs)[0]`: is the bracket that begins here only the first part of a place?
    fn bracket_goes_on(&self) -> bool {
        let mut depth = 0;
        for (i, t) in self.toks[self.pos..].iter().enumerate() {
            match &t.tok {
                Tok::Op("(" | "[" | "{") => depth += 1,
                Tok::Op(")" | "]" | "}") => depth -= 1,
                _ => {}
            }
            if depth == 0 {
                return i > 0 && matches!(self.toks.get(self.pos + i + 1).map(|t| &t.tok), Some(Tok::Op("." | "[" | "(")));
            }
        }
        false
    }
    fn target_list(&mut self) -> Res<Expr> {
        let sp = self.span();
        let first = self.target_atom()?;
        if !self.at(",") {
            return Ok(first);
        }
        let mut v = vec![first];
        while self.eat(",") {
            if self.at("in") || self.at(")") || self.at("]") {
                break;
            }
            v.push(self.target_atom()?);
        }
        Ok(e(EK::Tuple(v), sp))
    }

    // ---------------------------------------------------------------- expressions
    fn expr_or_tuple(&mut self) -> Res<Expr> {
        self.star_expr_or_tuple()
    }
    fn star_expr(&mut self) -> Res<Expr> {
        let sp = self.span();
        if self.eat("*") {
            let x = self.bit_or()?;
            return Ok(e(EK::Star(Box::new(x)), sp));
        }
        self.named_expr()
    }
    fn star_expr_or_tuple(&mut self) -> Res<Expr> {
        let sp = self.span();
        let first = self.star_expr()?;
        if !self.at(",") {
            return Ok(first);
        }
        let mut v = vec![first];
        while self.eat(",") {
            if self.line_done() || matches!(self.peek(), Tok::Op("=" | ")" | "]" | "}" | ":")) {
                break;
            }
            v.push(self.star_expr()?);
        }
        let last = v.last().unwrap().span;
        let len = if last.line == sp.line { last.col + last.len - sp.col } else { sp.len };
        Ok(e(EK::Tuple(v), Span { len, ..sp }))
    }
    /// Expression that may be a walrus `name := value`.
    fn named_expr(&mut self) -> Res<Expr> {
        if let (Tok::Name(n), true) = (self.peek().clone(), self.op_at(1, ":=")) {
            let sp = self.next().span;
            self.next();
            let v = self.expr()?;
            return Ok(e(EK::Walrus(n, Box::new(v)), sp));
        }
        self.expr()
    }

    pub fn expr(&mut self) -> Res<Expr> {
        self.depth += 1;
        if self.depth > 200 {
            return err(self.span(), "expression is nested too deeply");
        }
        let r = self.expr_inner();
        self.depth -= 1;
        r
    }
    fn expr_inner(&mut self) -> Res<Expr> {
        if self.at("lambda") {
            let span = self.next().span;
            let params = self.params(":", false)?;
            self.expect(":")?;
            let body = self.expr()?;
            let bs = body.span;
            let f = FuncDef {
                name: "<lambda>".into(), tparams: vec![], params, ret: None,
                body: Some(vec![Stmt { kind: SK::Return(Some(body)), span: bs }]), decorators: vec![], is_gen: false,
                is_lambda: true, ext: None, span,
            };
            return Ok(e(EK::Lambda(Rc::new(f)), span));
        }
        let x = self.or_expr()?;
        if self.at("if") {
            let sp = x.span;
            self.next();
            let c = self.or_expr()?;
            if !self.at("else") {
                return Err(Error::new(self.span(), "expected 'else' in a conditional expression")
                    .hint("write 'a if condition else b'"));
            }
            self.next();
            let y = self.expr()?;
            return Ok(e(EK::Cond(Box::new(c), Box::new(x), Box::new(y)), sp));
        }
        Ok(x)
    }
    fn or_expr(&mut self) -> Res<Expr> {
        let mut x = self.and_expr()?;
        while self.at("or") {
            self.next();
            let y = self.and_expr()?;
            let sp = join(x.span, y.span);
            x = e(EK::Or(Box::new(x), Box::new(y)), sp);
        }
        Ok(x)
    }
    fn and_expr(&mut self) -> Res<Expr> {
        let mut x = self.not_expr()?;
        while self.at("and") {
            self.next();
            let y = self.not_expr()?;
            let sp = join(x.span, y.span);
            x = e(EK::And(Box::new(x), Box::new(y)), sp);
        }
        Ok(x)
    }
    fn not_expr(&mut self) -> Res<Expr> {
        if self.at("not") {
            let sp = self.next().span;
            let x = self.not_expr()?;
            let sp = join(sp, x.span);
            return Ok(e(EK::Not(Box::new(x)), sp));
        }
        self.comparison()
    }
    fn comparison(&mut self) -> Res<Expr> {
        let first = self.coalesce()?;
        let mut rest = vec![];
        loop {
            let op = match self.peek() {
                Tok::Op("==") => CmpOp::Eq,
                Tok::Op("!=") => CmpOp::Ne,
                Tok::Op("<") => CmpOp::Lt,
                Tok::Op("<=") => CmpOp::Le,
                Tok::Op(">") => CmpOp::Gt,
                Tok::Op(">=") => CmpOp::Ge,
                Tok::Op("in") => CmpOp::In,
                Tok::Op("not") if self.op_at(1, "in") => {
                    self.next();
                    CmpOp::NotIn
                }
                Tok::Op("is") => {
                    if self.op_at(1, "not") {
                        self.next();
                        CmpOp::IsNot
                    } else {
                        CmpOp::Is
                    }
                }
                _ => break,
            };
            self.next();
            rest.push((op, self.coalesce()?));
        }
        if rest.is_empty() {
            return Ok(first);
        }
        let sp = join(first.span, rest.last().unwrap().1.span);
        Ok(e(EK::Cmp(Box::new(first), rest), sp))
    }
    fn coalesce(&mut self) -> Res<Expr> {
        let x = self.bit_or()?;
        if self.at("??") {
            self.next();
            let y = self.coalesce()?;
            let sp = join(x.span, y.span);
            return Ok(e(EK::Coalesce(Box::new(x), Box::new(y)), sp));
        }
        Ok(x)
    }
    fn bin_level(&mut self, ops: &[(&str, BinOp)], next: fn(&mut Self) -> Res<Expr>) -> Res<Expr> {
        let mut x = next(self)?;
        while let Tok::Op(o) = self.peek() {
            let Some((_, b)) = ops.iter().find(|(s, _)| s == o) else { break };
            let b = *b;
            let sp = self.next().span;
            if b == BinOp::And && self.at("&") {
                return Err(Error::new(sp, "Cypra has no '&&'").hint("use 'and'"));
            }
            if b == BinOp::Or && self.at("|") {
                return Err(Error::new(sp, "Cypra has no '||'").hint("use 'or'"));
            }
            let y = next(self)?;
            let sp = join(x.span, y.span);
            x = e(EK::Bin(b, Box::new(x), Box::new(y)), sp);
        }
        Ok(x)
    }
    fn bit_or(&mut self) -> Res<Expr> {
        self.bin_level(&[("|", BinOp::Or)], Self::bit_xor)
    }
    fn bit_xor(&mut self) -> Res<Expr> {
        self.bin_level(&[("^", BinOp::Xor)], Self::bit_and)
    }
    fn bit_and(&mut self) -> Res<Expr> {
        self.bin_level(&[("&", BinOp::And)], Self::shift)
    }
    fn shift(&mut self) -> Res<Expr> {
        self.bin_level(&[("<<", BinOp::Shl), (">>", BinOp::Shr)], Self::sum)
    }
    fn sum(&mut self) -> Res<Expr> {
        self.bin_level(&[("+", BinOp::Add), ("-", BinOp::Sub), ("+%", BinOp::WAdd), ("-%", BinOp::WSub)], Self::term)
    }
    fn term(&mut self) -> Res<Expr> {
        self.bin_level(
            &[("*", BinOp::Mul), ("/", BinOp::Div), ("//", BinOp::FloorDiv), ("%", BinOp::Mod), ("*%", BinOp::WMul), ("@", BinOp::MatMul)],
            Self::unary,
        )
    }
    fn unary(&mut self) -> Res<Expr> {
        let sp = self.span();
        let op = match self.peek() {
            Tok::Op("-") => UnOp::Neg,
            Tok::Op("+") => UnOp::Pos,
            Tok::Op("~") => UnOp::Inv,
            Tok::Op("!") => return Err(Error::new(sp, "Cypra has no '!' prefix operator").hint("use 'not'")),
            _ => return self.power(),
        };
        self.next();
        self.depth += 1;
        if self.depth > 200 {
            return err(sp, "expression is nested too deeply");
        }
        let x = self.unary()?;
        self.depth -= 1;
        let sp = join(sp, x.span);
        Ok(e(EK::Un(op, Box::new(x)), sp))
    }
    fn power(&mut self) -> Res<Expr> {
        if self.name_is(0, "await") && matches!(self.peek_at(1), Tok::Name(_) | Tok::Op("(" | "[" | "None")) {
            let sp = self.next().span;
            let x = self.postfix()?;
            let sp = join(sp, x.span);
            return Ok(e(EK::Call(Box::new(e(EK::Name("__await".into()), sp)), vec![Arg { name: None, star: false, value: x }]), sp));
        }
        let x = self.postfix()?;
        if self.at("**") {
            self.next();
            let y = self.unary()?;
            let sp = join(x.span, y.span);
            return Ok(e(EK::Bin(BinOp::Pow, Box::new(x), Box::new(y)), sp));
        }
        Ok(x)
    }

    fn postfix(&mut self) -> Res<Expr> {
        let mut x = self.atom()?;
        loop {
            let sp = x.span;
            match self.peek() {
                Tok::Op("(") => {
                    let args = self.call_args()?;
                    let sp = join(sp, self.prev_span());
                    x = e(EK::Call(Box::new(x), args), sp);
                }
                Tok::Op("[") => {
                    self.next();
                    x = self.subscript(x)?;
                    x.span = join(sp, self.prev_span());
                }
                Tok::Op(".") => {
                    self.next();
                    let (n, s2) = match self.peek().clone() {
                        // allow keyword-named attributes from other languages' habits only for `match`-like soft names
                        Tok::Name(n) => (n, self.next().span),
                        _ => self.ident("an attribute name")?,
                    };
                    x = e(EK::Attr(Box::new(x), n), join(sp, s2));
                }
                Tok::Float(_) if self.span().line == sp.line && self.span().col == sp.col + sp.len => {
                    return Err(Error::new(self.span(), "a number cannot follow here").hint("the first element of a tuple is t[0]"));
                }
                Tok::Op("?.") => {
                    self.next();
                    let (n, s2) = self.ident("an attribute name")?;
                    x = e(EK::SafeAttr(Box::new(x), n), join(sp, s2));
                }
                Tok::Op("!") => {
                    let s2 = self.next().span;
                    x = e(EK::Unwrap(Box::new(x)), join(sp, s2));
                }
                Tok::Op("?") if self.op_at(1, "[") => {
                    return Err(Error::new(self.span(), "Cypra has no '?['").hint("write xs![0], or check 'if xs is not None:' first"));
                }
                Tok::Op("?") => {
                    let s2 = self.next().span;
                    let t = expr_to_type(&x).ok_or_else(|| {
                        Error::new(s2, "unexpected '?'").hint("use 'a if cond else b', 'x ?? default' or 'x?.field'")
                    })?;
                    let span = join(sp, s2);
                    x = e(EK::Type(Box::new(TypeExpr { kind: TK::Opt(Box::new(t)), span })), span);
                }
                _ => return Ok(x),
            }
        }
    }

    fn call_args(&mut self) -> Res<Vec<Arg>> {
        self.expect("(")?;
        let mut args: Vec<Arg> = vec![];
        while !self.at(")") {
            if self.eat("**") {
                // f(**{"a": 1}) is f(a=1); the checker reports other uses that are not for Python functions
                let value = self.expr()?;
                match value.kind {
                    EK::Dict(v) if v.iter().all(|(k, _)| matches!(k.kind, EK::Str(_))) => args.extend(v.into_iter().map(|(k, value)| {
                        let EK::Str(k) = k.kind else { unreachable!() };
                        Arg { name: Some(k), star: false, value }
                    })),
                    _ => args.push(Arg { name: Some("**".into()), star: false, value }),
                }
                if !self.eat(",") {
                    break;
                }
                continue;
            }
            let star = self.eat("*");
            let name = match (self.peek().clone(), self.op_at(1, "=")) {
                (Tok::Name(n), true) if !star => {
                    self.next();
                    self.next();
                    Some(n)
                }
                _ => None,
            };
            if name.is_none() && !star && args.iter().any(|a| a.name.is_some()) {
                return err(self.span(), "a positional argument cannot follow keyword arguments");
            }
            let sp = self.span();
            let mut value = self.named_expr()?;
            if self.at("for") {
                value = self.comprehension(CompKind::Gen, value, None, sp)?;
            }
            // f(k=1, *xs): what is passed by position is evaluated before what is passed by name; f(*[a, b]) is f(a, b)
            let at = if name.is_none() { args.iter().position(|a| a.name.is_some()).unwrap_or(args.len()) } else { args.len() };
            match value.kind {
                EK::List(v) | EK::Tuple(v) if star => {
                    let one = |x: Expr| match x.kind {
                        EK::Star(x) => Arg { name: None, star: true, value: *x },
                        _ => Arg { name: None, star: false, value: x },
                    };
                    drop(args.splice(at..at, v.into_iter().map(one)));
                }
                _ => args.insert(at, Arg { name, star, value }),
            }
            if !self.eat(",") {
                break;
            }
        }
        self.expect(")")?;
        Ok(args)
    }

    fn dict_item(&mut self) -> Res<(Expr, Expr)> {
        let sp = self.span();
        if self.eat("**") {
            let x = self.expr()?;
            return Ok((e(EK::Star(Box::new(x)), sp), e(EK::None, sp)));
        }
        let k = self.expr()?;
        self.expect(":")?;
        Ok((k, self.expr()?))
    }

    fn subscript(&mut self, base: Expr) -> Res<Expr> {
        let sp = self.span();
        let b = Box::new(base);
        let part = |p: &mut Self| -> Res<Option<Box<Expr>>> {
            if p.at(":") || p.at("]") || p.at(",") { Ok(None) } else { Ok(Some(Box::new(p.expr()?))) }
        };
        // one index or slice, or several of them separated by commas (Python arrays)
        let mut v: Vec<Expr> = vec![];
        let mut comma = false;
        while !self.at("]") {
            let isp = self.span();
            let lo = part(self)?;
            if self.eat(":") {
                let hi = part(self)?;
                let step = if self.eat(":") { part(self)? } else { None };
                if v.is_empty() && self.eat("]") {
                    return Ok(e(EK::Slice(b, lo, hi, step), sp));
                }
                let args = [lo, hi, step].map(|x| Arg { name: None, star: false, value: x.map(|x| *x).unwrap_or(e(EK::None, isp)) });
                v.push(e(EK::Call(Box::new(e(EK::Name("$slice".into()), isp)), args.to_vec()), isp));
            } else {
                match lo {
                    Some(x) => v.push(*x),
                    None => return err(isp, "expected an index"),
                }
            }
            if !self.eat(",") {
                break;
            }
            comma = true;
        }
        self.expect("]")?;
        if v.is_empty() {
            return err(sp, "expected an index");
        }
        if comma {
            let isp = v[0].span;
            return Ok(e(EK::Index(b, Box::new(e(EK::Tuple(v), isp))), sp));
        }
        let first = v.pop().unwrap();
        let first = if matches!(first.kind, EK::Tuple(_)) { let s = first.span; e(EK::Paren(Box::new(first)), s) } else { first };
        Ok(e(EK::Index(b, Box::new(first)), sp))
    }

    fn comprehension(&mut self, kind: CompKind, elt: Expr, val: Option<Expr>, sp: Span) -> Res<Expr> {
        let mut clauses = vec![];
        while self.at("for") {
            self.next();
            let target = self.target_list()?;
            self.expect("in")?;
            let iter = self.or_expr()?;
            let mut ifs = vec![];
            while self.eat("if") {
                let c = if let (Tok::Name(_), true) = (self.peek(), self.op_at(1, ":=")) { self.named_expr()? } else { self.or_expr()? };
                ifs.push(c);
            }
            clauses.push(CompFor { target, iter, ifs });
        }
        Ok(e(EK::Comp { kind, elt: Box::new(elt), val: val.map(Box::new), clauses, parallel: false }, sp))
    }

    fn fparts(&mut self, pieces: Vec<FPiece>) -> Res<Vec<FPart>> {
        let mut out = vec![];
        for p in pieces {
            out.push(match p {
                FPiece::Lit(s) => FPart::Lit(s),
                FPiece::Expr { src, span, debug, conv, spec } => {
                    let toks = tokenize_expr(&src, span)?;
                    let mut sub = Parser::new(toks, self.depth);
                    let x = sub.expr_or_tuple()?;
                    if !matches!(sub.peek(), Tok::Eof) {
                        return err(sub.span(), format!("unexpected {} in f-string expression", sub.describe()));
                    }
                    let conv = if debug && conv == 0 && spec.is_empty() { b'r' } else { conv };
                    FPart::Expr { e: x, conv, spec: self.fparts(spec)? }
                }
            });
        }
        Ok(out)
    }

    fn atom(&mut self) -> Res<Expr> {
        let t = self.next();
        let sp = t.span;
        let kind = match t.tok {
            Tok::Int(v) => EK::Int(v),
            Tok::Float(v) => EK::Float(v),
            // 2j is complex(0.0, 2.0), whatever the program calls `complex`
            Tok::Imag(v) => {
                let arg = |v: f64| Arg { name: None, star: false, value: Expr { kind: EK::Float(v), span: sp } };
                EK::Call(Box::new(Expr { kind: EK::Name("!complex".into()), span: sp }), vec![arg(0.0), arg(v)])
            }
            Tok::Bytes(mut b) => {
                while matches!(self.peek(), Tok::Bytes(_)) {
                    let Tok::Bytes(more) = self.next().tok else { unreachable!() };
                    b.extend(more);
                }
                EK::Bytes(b)
            }
            Tok::Str(_) | Tok::FStr(_) => {
                // adjacent literals concatenate
                let mut parts = vec![];
                let mut t = Some(t.tok);
                let mut any_f = false;
                while let Some(tok) = t {
                    match tok {
                        Tok::Str(s) => parts.push(FPart::Lit(s)),
                        Tok::FStr(p) => {
                            any_f = true;
                            parts.extend(self.fparts(p)?);
                        }
                        _ => unreachable!(),
                    }
                    t = if matches!(self.peek(), Tok::Str(_) | Tok::FStr(_)) { Some(self.next().tok) } else { None };
                }
                if any_f {
                    EK::FStr(parts)
                } else {
                    EK::Str(parts.into_iter().map(|p| if let FPart::Lit(s) = p { s } else { String::new() }).collect())
                }
            }
            Tok::Name(n) => {
                if n == "spawn" && matches!(self.peek(), Tok::Name(_)) {
                    let call = self.postfix()?;
                    return Ok(e(EK::Spawn(Box::new(call)), sp));
                }
                if n == "parallel" && self.at("[") && self.span().col > sp.col + sp.len {
                    let mut c = self.atom()?;
                    if let EK::Comp { parallel, .. } = &mut c.kind {
                        *parallel = true;
                        return Ok(c);
                    }
                    return err(sp, "'parallel' must be followed by a list comprehension or a 'for' loop");
                }
                EK::Name(n)
            }
            Tok::Op("True") => EK::Bool(true),
            Tok::Op("False") => EK::Bool(false),
            Tok::Op("None") => EK::None,
            Tok::Op("...") => EK::Name("!Ellipsis".into()),
            Tok::Op("(") => {
                if self.eat(")") {
                    return Ok(e(EK::Tuple(vec![]), sp));
                }
                let first = self.star_expr()?;
                if self.at("for") {
                    let c = self.comprehension(CompKind::Gen, first, None, sp)?;
                    self.expect(")")?;
                    return Ok(c);
                }
                if self.at(",") {
                    let mut v = vec![first];
                    while self.eat(",") {
                        if self.at(")") {
                            break;
                        }
                        v.push(self.star_expr()?);
                    }
                    self.expect(")")?;
                    return Ok(e(EK::Tuple(v), join(sp, self.prev_span())));
                }
                self.expect(")")?;
                let mut x = first;
                x.span = join(sp, self.prev_span());
                return Ok(x);
            }
            Tok::Op("[") => {
                if self.eat("]") {
                    return Ok(e(EK::List(vec![]), join(sp, self.prev_span())));
                }
                let first = self.star_expr()?;
                if self.at("for") {
                    let c = self.comprehension(CompKind::List, first, None, sp)?;
                    self.expect("]")?;
                    return Ok(c);
                }
                let mut v = vec![first];
                while self.eat(",") {
                    if self.at("]") {
                        break;
                    }
                    v.push(self.star_expr()?);
                }
                self.expect("]")?;
                return Ok(e(EK::List(v), join(sp, self.prev_span())));
            }
            Tok::Op("{") => {
                if self.eat("}") {
                    return Ok(e(EK::Dict(vec![]), join(sp, self.prev_span())));
                }
                if self.at("**") {
                    // {**a, "k": v}: the key of an unpacked dict is a starred expression
                    let mut items = vec![];
                    while !self.at("}") {
                        items.push(self.dict_item()?);
                        if !self.eat(",") {
                            break;
                        }
                    }
                    self.expect("}")?;
                    return Ok(e(EK::Dict(items), join(sp, self.prev_span())));
                }
                let first = self.star_expr()?;
                if self.eat(":") {
                    let v = self.expr()?;
                    if self.at("for") {
                        let c = self.comprehension(CompKind::Dict, first, Some(v), sp)?;
                        self.expect("}")?;
                        return Ok(c);
                    }
                    let mut items = vec![(first, v)];
                    while self.eat(",") {
                        if self.at("}") {
                            break;
                        }
                        items.push(self.dict_item()?);
                    }
                    self.expect("}")?;
                    return Ok(e(EK::Dict(items), join(sp, self.prev_span())));
                }
                if self.at("for") {
                    let c = self.comprehension(CompKind::Set, first, None, sp)?;
                    self.expect("}")?;
                    return Ok(c);
                }
                let mut v = vec![first];
                while self.eat(",") {
                    if self.at("}") {
                        break;
                    }
                    v.push(self.star_expr()?);
                }
                self.expect("}")?;
                return Ok(e(EK::Set(v), join(sp, self.prev_span())));
            }
            tok => {
                self.pos = self.pos.saturating_sub(if matches!(tok, Tok::Eof) { 0 } else { 1 });
                let mut er = Error::new(sp, format!("expected an expression but found {}", self.describe()));
                let before = |k: usize| self.pos.checked_sub(k).map(|i| &self.toks[i].tok);
                match (before(2), before(1), &tok) {
                    (Some(Tok::Op("+")), Some(Tok::Op("+")), _) | (Some(Tok::Op("-")), Some(Tok::Op("-")), _) => {
                        return Err(Error::new(sp, "Cypra has no ++ or --").hint("use 'x += 1' or 'x -= 1'"));
                    }
                    (_, Some(Tok::Op("!=")), Tok::Op("=")) | (_, Some(Tok::Op("<")), Tok::Op(">")) => {
                        return Err(Error::new(sp, "this comparison operator does not exist").hint("use '!='"));
                    }
                    (_, Some(Tok::Op("==")), Tok::Op("=")) => return Err(Error::new(sp, "Cypra has no '==='").hint("use '=='")),
                    _ => {}
                }
                er = match tok {
                    Tok::Op("&") => er.hint("use 'and' instead of '&&'"),
                    Tok::Op("|") => er.hint("use 'or' instead of '||'"),
                    Tok::Op("yield") => er.hint("'yield' is a statement; it cannot be used inside an expression"),
                    Tok::Op("=") => er.hint("use '==' to compare"),
                    _ => er,
                };
                return Err(er);
            }
        };
        Ok(e(kind, sp))
    }

    // ---------------------------------------------------------------- types
    pub fn type_expr(&mut self) -> Res<TypeExpr> {
        let mut t = self.type_atom()?;
        loop {
            let sp = t.span;
            if self.eat("?") {
                t = TypeExpr { kind: TK::Opt(Box::new(t)), span: sp };
            } else if self.at("|") {
                self.next();
                let o = self.type_atom()?;
                let is_none = |t: &TypeExpr| matches!(&t.kind, TK::Name(n, _) if n == "None");
                if is_none(&o) {
                    t = TypeExpr { kind: TK::Opt(Box::new(t)), span: sp };
                } else if is_none(&t) {
                    t = TypeExpr { kind: TK::Opt(Box::new(o)), span: sp };
                } else {
                    t = union_type(t, o, sp);
                }
            } else {
                return Ok(t);
            }
        }
    }
    fn type_atom(&mut self) -> Res<TypeExpr> {
        self.depth += 1;
        if self.depth > 200 {
            return err(self.span(), "type is nested too deeply");
        }
        let r = self.type_atom_inner();
        self.depth -= 1;
        r
    }
    fn type_atom_inner(&mut self) -> Res<TypeExpr> {
        let span = self.span();
        let kind = match self.peek().clone() {
            Tok::Op("None") => {
                self.next();
                TK::Name("None".into(), vec![])
            }
            Tok::Op("(") => {
                self.next();
                let mut v = vec![];
                let mut comma = false;
                while !self.at(")") {
                    v.push(self.type_expr()?);
                    if !self.eat(",") {
                        break;
                    }
                    comma = true;
                }
                self.expect(")")?;
                if v.len() == 1 && !comma {
                    return Ok(v.pop().unwrap());
                }
                TK::Tuple(v)
            }
            Tok::Name(n) if n == "fn" && self.op_at(1, "(") => {
                self.next();
                self.next();
                let mut v = vec![];
                while !self.at(")") {
                    v.push(self.type_expr()?);
                    if !self.eat(",") {
                        break;
                    }
                }
                self.expect(")")?;
                let r = if self.eat("->") { self.type_expr()? } else { TypeExpr { kind: TK::Name("None".into(), vec![]), span } };
                TK::Fn(v, Box::new(r))
            }
            Tok::Str(s) => {
                // quoted forward reference
                self.next();
                let toks = tokenize_expr(&s, Span { col: span.col + 1, ..span })?;
                let mut sub = Parser::new(toks, self.depth);
                sub.class_name = self.class_name.clone();
                return sub.type_expr();
            }
            Tok::Name(_) => {
                let mut n = self.ident("a type")?.0;
                while self.eat(".") {
                    n = format!("{n}.{}", self.ident("a type name")?.0);
                }
                let mut args = vec![];
                let short = n.strip_prefix("typing.").unwrap_or(&n).to_string();
                if short == "Literal" && self.eat("[") {
                    let first = self.expr()?;
                    while self.eat(",") {
                        self.expr()?;
                    }
                    self.expect("]")?;
                    let t = match first.kind {
                        EK::Str(_) => "str",
                        EK::Bool(_) => "bool",
                        _ => "int",
                    };
                    return Ok(TypeExpr { kind: TK::Name(t.into(), vec![]), span });
                }
                if self.eat("[") {
                    if self.at("]") {
                        return Err(Error::new(self.span(), "expected a type inside '[]'").hint(format!("a list of {n} is written list[{n}]")));
                    }
                    if short == "Callable" && self.at("...") {
                        self.next();
                        self.expect(",")?;
                        self.type_expr()?;
                        self.expect("]")?;
                        return Ok(TypeExpr { kind: TK::Name("Callable".into(), vec![]), span });
                    }
                    if short == "Callable" && self.eat("[") {
                        while !self.at("]") {
                            args.push(self.type_expr()?);
                            if !self.eat(",") {
                                break;
                            }
                        }
                        self.expect("]")?;
                        self.expect(",")?;
                        let r = self.type_expr()?;
                        self.expect("]")?;
                        return Ok(TypeExpr { kind: TK::Fn(args, Box::new(r)), span });
                    }
                    while !self.at("]") {
                        let at = self.span();
                        if self.eat("...") {
                            args.push(TypeExpr { kind: TK::Name("...".into(), vec![]), span: at });
                        } else {
                            args.push(self.type_expr()?);
                        }
                        if !self.eat(",") {
                            break;
                        }
                    }
                    self.expect("]")?;
                }
                if let ("Self" | "typing.Self", Some((c, tp))) = (n.as_str(), &self.class_name) {
                    let args = tp.iter().map(|p| TypeExpr { kind: TK::Name(p.clone(), vec![]), span }).collect();
                    return Ok(TypeExpr { kind: TK::Name(c.clone(), args), span });
                }
                if short == "Union" {
                    let mut it = args.into_iter();
                    let first = it.next().ok_or_else(|| Error::new(span, "Union needs its types: Union[int, None]"))?;
                    let is_none = |t: &TypeExpr| matches!(&t.kind, TK::Name(n, _) if n == "None");
                    return Ok(it.fold(first, |a, b| {
                        if is_none(&b) { TypeExpr { kind: TK::Opt(Box::new(a)), span } } else if is_none(&a) { TypeExpr { kind: TK::Opt(Box::new(b)), span } } else { union_type(a, b, span) }
                    }));
                }
                if n != short && !matches!(short.as_str(), "NamedTuple" | "Protocol" | "Generic" | "Any") {
                    n = short;
                }
                match (n.as_str(), args.len()) {
                    ("Optional", 1) => TK::Opt(Box::new(args.pop().unwrap())),
                    ("tuple" | "Tuple", 1..) => tuple_type(args),
                    _ => TK::Name(n, args),
                }
            }
            _ => return err(span, format!("expected a type but found {}", self.describe())),
        };
        Ok(TypeExpr { kind, span: join(span, self.prev_span()) })
    }
}

pub fn join(a: Span, b: Span) -> Span {
    if a.line == b.line && b.col + b.len > a.col {
        Span { len: b.col + b.len - a.col, ..a }
    } else {
        a
    }
}

/// `tuple[()]` is the type of the empty tuple.
fn tuple_type(args: Vec<TypeExpr>) -> TK {
    match &args[..] {
        [TypeExpr { kind: TK::Tuple(v), .. }] if v.is_empty() => TK::Tuple(vec![]),
        [t, TypeExpr { kind: TK::Name(n, _), .. }] if matches!(n.as_str(), "..." | "!Ellipsis") => TK::Name("!vartuple".into(), vec![t.clone()]),
        _ => TK::Tuple(args),
    }
}

/// Reinterprets an expression such as `dict[str, int]` as a type.
pub fn expr_to_type(x: &Expr) -> Option<TypeExpr> {
    let span = x.span;
    let kind = match &x.kind {
        EK::Type(t) => return Some((**t).clone()),
        EK::Paren(x) => return expr_to_type(x),
        EK::Name(n) => TK::Name(n.clone(), vec![]),
        EK::None => TK::Name("None".into(), vec![]),
        EK::Attr(b, n) => match expr_to_type(b)?.kind {
            TK::Name(m, a) if a.is_empty() => TK::Name(format!("{m}.{n}"), vec![]),
            _ => return None,
        },
        EK::Tuple(v) => TK::Tuple(v.iter().map(expr_to_type).collect::<Option<_>>()?),
        EK::Index(b, i) => {
            let TK::Name(n, a) = expr_to_type(b)?.kind else { return None };
            if !a.is_empty() {
                return None;
            }
            let args = match &i.kind {
                EK::Tuple(v) => v.iter().map(expr_to_type).collect::<Option<Vec<_>>>()?,
                _ => vec![expr_to_type(i)?],
            };
            match n.as_str() {
                "tuple" => tuple_type(args),
                "Optional" => TK::Opt(Box::new(args.into_iter().next()?)),
                _ => TK::Name(n, args),
            }
        }
        EK::Bin(BinOp::Or, a, b) if matches!(b.kind, EK::None) => TK::Opt(Box::new(expr_to_type(a)?)),
        _ => return None,
    };
    Some(TypeExpr { kind, span })
}

/// `from python import a, b as c`: assigns Python objects to names.
fn python_import(names: Vec<(String, String)>, sp: Span) -> SK {
    let load = |p: &str| {
        let value = e(EK::Str(p.to_string()), sp);
        e(EK::Call(Box::new(e(EK::Name("$pyimport".into()), sp)), vec![Arg { name: None, star: false, value }]), sp)
    };
    let mut v: Vec<(Expr, Expr)> = names.iter().map(|(p, n)| (e(EK::Name(n.clone()), sp), load(p))).collect();
    if v.len() == 1 {
        let (n, x) = v.pop().unwrap();
        return SK::Assign(vec![n], x);
    }
    let (ns, xs): (Vec<Expr>, Vec<Expr>) = v.into_iter().unzip();
    SK::Assign(vec![e(EK::Tuple(ns), sp)], e(EK::Tuple(xs), sp))
}

/// `A | B`: a float for numbers; otherwise only good where the compiler finds the type by itself.
fn union_type(a: TypeExpr, b: TypeExpr, span: Span) -> TypeExpr {
    let is = |t: &TypeExpr, n: &[&str]| matches!(&t.kind, TK::Name(m, _) if n.contains(&m.as_str()));
    if let TK::Opt(x) = a.kind {
        return TypeExpr { kind: TK::Opt(Box::new(union_type(*x, b, span))), span };
    }
    let number = is(&a, &["int", "float", "bool"]) && is(&b, &["int", "float", "bool"]);
    TypeExpr { kind: TK::Name("$union".into(), if number { vec![] } else { vec![a, b] }), span }
}

/// An annotation that says less than the values do, such as `Any`, `dict`, `Sequence[int]` or `int | str`: the type of the variable is found out,
/// a function is specialised for every type it is called with.
fn vague(t: &TypeExpr, param: bool) -> bool {
    match &t.kind {
        TK::Name(n, a) => {
            let short = n.rsplit('.').next().unwrap();
            let bare = a.is_empty() && matches!(short, "Any" | "object" | "Callable" | "list" | "dict" | "set" | "tuple" | "List" | "Dict" | "Set" | "Tuple" | "type" | "Type" | "$union"
                | "Iterable" | "Iterator" | "Generator" | "Sequence" | "Mapping" | "Collection" | "Hashable" | "Sized" | "Number" | "SupportsFloat" | "SupportsInt" | "TextIO" | "IO" | "deque" | "defaultdict" | "Counter" | "OrderedDict" | "frozenset" | "FrozenSet" | "range" | "ArrayLike" | "DTypeLike");
            // np.float64, NDArray[np.int64]: Cypra knows better than these say
            let numpy = short == "NDArray" || matches!(n.split_once('.'), Some(("np" | "numpy", "float64" | "float32" | "int64" | "int32" | "uint8" | "bool_" | "floating" | "integer" | "number" | "generic" | "dtype")));
            let bare = bare || numpy;
            bare || n == "$union" || short == "type" || short == "Type"
                || (param && matches!(short, "Iterable" | "Sequence" | "Mapping" | "Collection" | "MutableSequence" | "MutableMapping" | "Container" | "AbstractSet"))
                || a.iter().any(|x| vague(x, false))
        }
        TK::Opt(x) => vague(x, param),
        TK::Tuple(v) => v.iter().any(|x| vague(x, false)),
        TK::Fn(v, r) => v.iter().any(|x| vague(x, false)) || vague(r, false),
    }
}

/// `@cache` on a function inside of another one that calls itself: the function that the decorator makes does not exist yet where the body mentions
/// it. So the function remembers its results itself, in a dictionary that belongs to this call of the outer function, as in Python.
fn remembering(f: &FuncDef) -> Res<Option<(Stmt, Stmt)>> {
    let (n, sp) = (&f.name, f.span);
    let plain = f.params.iter().all(|p| !p.star && p.only != 3) && !f.params.is_empty() && !f.is_gen;
    let Some(body) = f.body.clone().filter(|b| plain && b.iter().any(|s| crate::check::syntax::mentions_call(s, n))) else { return Ok(None) };
    let names: Vec<&str> = f.params.iter().map(|p| p.name.as_str()).collect();
    let key = if names.len() == 1 { names[0].to_string() } else { format!("({})", names.join(", ")) };
    let src = format!("__seen_{n} = {{}}\ndef {n}():\n    __k = {key}\n    if __k in __seen_{n}: return __seen_{n}[__k]\n    def __first(): pass\n    __r = __first()\n    __seen_{n}[__k] = __r\n    return __r\n");
    let mut v = Parser::at_place(&src, sp)?;
    let (Some(mut g), Some(table)) = (v.pop(), Some(v.remove(0))) else { return Ok(None) };
    if let SK::Def(d) = &mut g.kind {
        let d = Rc::make_mut(d);
        (d.params, d.ret, d.tparams) = (f.params.clone(), f.ret.clone(), f.tparams.clone());
        for s in d.body.iter_mut().flatten() {
            if let SK::Def(inner) = &mut s.kind {
                let inner = Rc::make_mut(inner);
                (inner.body, inner.ret) = (Some(body.clone()), f.ret.clone());
            }
        }
    }
    Ok(Some((table, g)))
}

/// `async def f(a): BODY` becomes `def f(a):` with BODY in a function of its own inside, and `return _coroutine(lambda: body(a))`: calling f
/// only makes an object, `await` runs it.
fn coroutine(f: FuncDef) -> FuncDef {
    let sp = f.span;
    let name = |n: &str| e(EK::Name(n.to_string()), sp);
    let args = f.params.iter().map(|p| Arg {
        name: match p.only {
            3 => Some("**".into()),
            2 if !p.star => Some(p.name.clone()),
            _ => None,
        },
        star: p.star && p.only != 3,
        value: name(&p.name),
    }).collect();
    let inner = FuncDef {
        name: format!("{}$raw", f.name), tparams: vec![], params: f.params.iter().map(|p| Param { default: None, ..p.clone() }).collect(),
        ret: f.ret.clone(), body: f.body.clone(), decorators: vec![], is_gen: false, is_lambda: false, ext: None, span: sp,
    };
    let run = FuncDef {
        name: "<lambda>".into(), tparams: vec![], params: vec![], ret: None, decorators: vec![], is_gen: false, is_lambda: true, ext: None, span: sp,
        body: Some(vec![Stmt { kind: SK::Return(Some(e(EK::Call(Box::new(name(&inner.name)), args), sp))), span: sp }]),
    };
    let make = e(EK::Call(Box::new(name("!_coroutine")), vec![Arg { name: None, star: false, value: e(EK::Lambda(Rc::new(run)), sp) }]), sp);
    let body = vec![Stmt { kind: SK::Def(Rc::new(inner)), span: sp }, Stmt { kind: SK::Return(Some(make)), span: sp }];
    FuncDef { ret: None, body: Some(body), ..f }
}
