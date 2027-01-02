//! What the editor wants to know about one file: errors, the meaning and type of every name, symbols, names in scope.
//!
//! `check_partial` stops at the first error. To keep going, the statement with the error is replaced by something
//! harmless on the same lines and the file is checked again, so positions never move. The result is plain data.
use super::docs;
use crate::ast::*;
use crate::check::{def_key, Checker, ModId, Sym};
use crate::diag::*;
use crate::lexer::{tokenize, tokenize_expr, FPiece, Tok, Token};
use crate::tast::*;
use crate::types::*;
use std::collections::{HashMap, HashSet};
use std::rc::Rc;
use std::sync::Arc;

/// A place in some file; lines and columns are 1-based, columns count code points.
#[derive(Clone, Debug, PartialEq)]
pub struct Loc {
    pub path: String,
    pub line: u32,
    pub col: u32,
    pub len: u32,
}

#[derive(Clone, Debug)]
pub struct Diag {
    pub line: u32,
    pub col: u32,
    pub len: u32,
    pub msg: String,
    pub notes: Vec<(String, Loc)>,
}

/// A name in the source that means something.
#[derive(Clone, Debug)]
pub struct Mark {
    pub line: u32,
    pub col: u32,
    pub len: u32,
    pub hover: Arc<str>,
    pub def: Option<Loc>,
    /// Inferred type to show after a declaration without annotation.
    pub inlay: Option<String>,
}

#[derive(Clone, Debug)]
pub struct Symbol {
    pub name: String,
    pub detail: String,
    pub kind: usize,
    pub line: u32,
    pub col: u32,
    pub len: u32,
    pub end: u32,
    pub children: Vec<Symbol>,
}

/// A completion; `kind` uses the protocol's CompletionItemKind numbers.
#[derive(Clone, Debug, PartialEq)]
pub struct Comp {
    pub label: String,
    pub kind: usize,
    pub detail: String,
    pub doc: String,
}

/// Names that a function body can use.
pub struct Visible {
    pub start: u32,
    pub end: u32,
    /// Empty lines up to here still belong to the function when they are indented deeper than `indent`.
    pub reach: u32,
    pub indent: u32,
    pub names: Vec<Comp>,
}

#[derive(Default)]
pub struct Analysis {
    pub text: String,
    pub diags: Vec<Diag>,
    pub marks: Vec<Mark>,
    pub symbols: Vec<Symbol>,
    pub scopes: Vec<Visible>,
    pub names: Vec<Comp>,
}

mod kind {
    pub const METHOD: usize = 2;
    pub const FUNCTION: usize = 3;
    pub const FIELD: usize = 5;
    pub const VARIABLE: usize = 6;
    pub const CLASS: usize = 7;
    pub const INTERFACE: usize = 8;
    pub const MODULE: usize = 9;
    pub const PROPERTY: usize = 10;
    pub const ENUM: usize = 13;
    pub const VARIANT: usize = 20;
    pub const STRUCT: usize = 22;
}

pub fn analyse(path: &str, text: &str) -> Analysis {
    let mut p = recover(path, text);
    let mut a = Analysis { text: text.to_string(), diags: std::mem::take(&mut p.diags), ..Analysis::default() };
    if p.m.is_none() {
        return a;
    }
    let mut r = Resolver::new(p);
    r.module();
    a.marks = r.marks;
    a.marks.sort_by_key(|m| (m.line, m.col));
    a.symbols = r.symbols;
    a.scopes = r.out_scopes;
    a.names = r.names;
    a
}

// -------------------------------------------------------------------------------------------- recovery from errors

struct Prog {
    c: Checker,
    file: u32,
    m: Option<ModId>,
    text: String,
    diags: Vec<Diag>,
}

/// A logical line: physical lines, nesting level and tokens.
struct Logical {
    start: u32,
    end: u32,
    level: usize,
    toks: Vec<Token>,
}
impl Logical {
    fn word(&self, i: usize) -> &str {
        match self.toks.get(i).map(|t| &t.tok) {
            Some(Tok::Op(o)) => o,
            Some(Tok::Name(n)) => n,
            _ => "",
        }
    }
    fn is_clause(&self) -> bool {
        matches!(self.toks[0].tok, Tok::Op("else" | "elif" | "except" | "finally"))
    }
}

fn logical_lines(file: u32, text: &str) -> Res<Vec<Logical>> {
    let mut out = vec![];
    let mut level = 0;
    let mut cur: Vec<Token> = vec![];
    for t in tokenize(file, text)? {
        match t.tok {
            Tok::Indent => level += 1,
            Tok::Dedent => level -= 1,
            Tok::Newline => {
                if let Some(f) = cur.first() {
                    out.push(Logical { start: f.span.line, end: t.span.line, level, toks: std::mem::take(&mut cur) });
                }
            }
            Tok::Eof => break,
            _ => cur.push(t),
        }
    }
    Ok(out)
}

fn loc(sp: Span) -> Loc {
    Loc { path: source_path(sp.file), line: sp.line, col: sp.col, len: sp.len }
}

fn recover(path: &str, text: &str) -> Prog {
    let began = std::time::Instant::now();
    let mut cur = text.strip_prefix('\u{feff}').unwrap_or(text).to_string();
    let mut diags: Vec<Diag> = vec![];
    let mut lost: HashSet<String> = HashSet::new();
    let mut brackets = false;
    let mut seen: HashMap<u32, u32> = HashMap::new();
    loop {
        let base = source_count() as u32;
        let (c, e) = crate::driver::check_partial(path, cur.clone());
        // after the prelude
        let file = base + 1;
        let m = c.modules.iter().position(|m| m.file == file);
        let mut prog = Prog { c, file, m, text: cur, diags };
        let Some(e) = e else { return prog };
        let own = if e.span.file == file { Some(e.span) } else { e.notes.iter().map(|n| n.1).find(|s| s.file == file) };
        let bracket = e.msg.contains("never closed") || e.msg.contains("does not match") || e.msg.starts_with("unmatched");
        let line = own.and_then(|s| prog.text.lines().nth(s.line as usize - 1)).unwrap_or("").to_string();
        let follow_up = words(&e.msg).chain(words(&line)).any(|w| lost.contains(w)) || (bracket && brackets) || e.msg == "restart";
        brackets |= bracket;
        if prog.diags.is_empty() || !follow_up {
            prog.diags.push(diagnostic(&e, file, own, &prog.text));
        }
        let next = own.and_then(|s| elide(&prog.text, file, s.line, &e.msg, &mut lost, &mut seen));
        match next {
            Some(t) if t != prog.text && prog.diags.len() < 20 && seen.len() < 25 && began.elapsed().as_millis() < 1200 => {
                cur = t;
                diags = prog.diags;
            }
            _ => return prog,
        }
    }
}


fn words(s: &str) -> impl Iterator<Item = &str> {
    s.split(|c: char| !(c.is_alphanumeric() || c == '_')).filter(|w| !w.is_empty())
}

fn diagnostic(e: &Error, file: u32, own: Option<Span>, text: &str) -> Diag {
    let mut msg = e.msg.clone();
    let mut sp = own.unwrap_or(Span { file, line: 1, col: 1, len: 1 });
    if e.span.file != file {
        msg = format!("in {}:{}: {msg}", source_path(e.span.file), e.span.line);
        if own.is_none() {
            // Put it on the import that brought the file in.
            let path = source_path(e.span.file);
            let stem = path.rsplit('/').next().unwrap_or("").trim_end_matches(".cyp");
            let import = text.lines().enumerate().find(|(_, l)| (l.starts_with("import ") || l.starts_with("from ")) && words(l).any(|w| w == stem));
            if let Some((i, l)) = import {
                sp = Span { file, line: i as u32 + 1, col: 1, len: l.chars().count() as u32 };
            }
        }
    }
    if let Some(h) = &e.hint {
        msg.push_str(&format!("\nhint: {h}"));
    }
    let notes = e.notes.iter().filter(|n| n.1 != sp && n.1.line > 0).map(|(m, s)| (m.clone(), loc(*s))).collect();
    Diag { line: sp.line, col: sp.col, len: sp.len, msg, notes }
}

/// Names that a statement (re)defines or changes; errors that mention them later may be a consequence of its removal.
fn bound(toks: &[Token], out: &mut HashSet<String>) {
    let (mut depth, mut eq) = (0, 0);
    for (i, t) in toks.iter().enumerate() {
        match t.tok {
            Tok::Op("(" | "[" | "{") => depth += 1,
            Tok::Op(")" | "]" | "}") => depth -= 1,
            Tok::Op("=") if depth == 0 => eq = i,
            _ => {}
        }
    }
    // `x: int = 1` binds only x; `f(x)` does not change f
    let colon = toks.iter().position(|t| matches!(t.tok, Tok::Op(":"))).unwrap_or(usize::MAX);
    let call = matches!(toks.get(1).map(|t| &t.tok), Some(Tok::Op("(")));
    let mut after = false;
    for (i, t) in toks.iter().enumerate() {
        match &t.tok {
            Tok::Name(n) => {
                if (i == 0 && !call) || (i < eq && i < colon) || after {
                    out.insert(n.clone());
                }
                after = matches!(n.as_str(), "struct" | "trait" | "enum" | "type");
            }
            Tok::Op("def" | "class" | "for" | "as" | "import" | "from" | "global" | "nonlocal") => after = true,
            Tok::Op(",") if after => {}
            _ => after = false,
        }
    }
}

/// Replaces the statement with an error on `line`, keeping the number of lines. None: nothing more to try.
fn elide(text: &str, file: u32, line: u32, msg: &str, lost: &mut HashSet<String>, seen: &mut HashMap<u32, u32>) -> Option<String> {
    let mut lines: Vec<String> = text.split('\n').map(|l| l.trim_end_matches('\r').to_string()).collect();
    let indent_of = |l: &str| -> String { l.chars().take_while(|c| c.is_whitespace()).collect() };
    let lls = match logical_lines(file, text) {
        Ok(l) => l,
        Err(e) => {
            let i = e.span.line as usize - 1;
            let l = lines.get(i)?.clone();
            let triple = l.contains("\"\"\"") || l.contains("'''");
            if matches!(l.trim(), "" | "pass") || (triple && e.msg.contains("unterminated")) {
                return None;
            }
            lost.extend(words(l.split('=').next().unwrap_or("")).map(String::from));
            *seen.entry(e.span.line).or_insert(0) += 1;
            let ws = indent_of(&l);
            let deeper = lines[i + 1..].iter().find(|x| !x.trim().is_empty()).is_some_and(|x| indent_of(x).len() > ws.len());
            lines[i] = if e.msg.contains("indentation") {
                String::new()
            } else if deeper && !l.trim_start().starts_with("def ") && !l.trim_start().starts_with("class ") {
                format!("{ws}if True:")
            } else if deeper {
                format!("{ws}{}:", l.trim_start().split(['(', ':', '[']).next().unwrap_or("").to_string() + if l.contains("def ") { "()" } else { "" })
            } else {
                format!("{ws}pass")
            };
            return Some(lines.join("\n"));
        }
    };
    if lls.is_empty() {
        return None;
    }
    let mut at = lls.iter().position(|l| l.start <= line && line <= l.end).unwrap_or(lls.len());
    if msg.starts_with("expected an indented block") {
        // Give the header above an empty body.
        let h = &lls[at.checked_sub(1)?];
        let last = h.toks.last()?.span;
        let l = lines.get_mut(last.line as usize - 1)?;
        let cut = l.char_indices().nth((last.col + last.len - 1) as usize).map_or(l.len(), |x| x.0);
        l.insert_str(cut, " pass");
        *seen.entry(h.start).or_insert(0) += 1;
        return Some(lines.join("\n"));
    }
    if at == lls.len() {
        at -= 1;
    }
    if msg == "unexpected indentation" {
        let mut n = at;
        while n < lls.len() && lls[n].level >= lls[at].level {
            (lls[n].start..=lls[n].end).for_each(|k| lines[k as usize - 1].clear());
            n += 1;
        }
        *seen.entry(lls[at].start).or_insert(0) += 1;
        return Some(lines.join("\n"));
    }
    let parent = |i: usize| lls[..i].iter().rposition(|l| l.level < lls[i].level);
    loop {
        let l = &lls[at];
        let times = seen.entry(l.start).or_insert(0);
        *times += 1;
        let first = *times == 1;
        let ws = indent_of(&lines[l.start as usize - 1]);
        let body = lls.get(at + 1).is_some_and(|n| n.level > l.level);
        bound(&l.toks, lost);
        if let Some(p) = parent(at) {
            if matches!(lls[p].word(0), "class" | "struct" | "trait" | "enum") {
                lost.insert(lls[p].word(1).to_string());
            }
        }
        let mut region = at..at + 1;
        while region.end < lls.len() && lls[region.end].level > l.level {
            region.end += 1;
        }
        if first && body {
            // Keep the body: replace only the header.
            let name = l.toks.iter().skip(1).find_map(|t| if let Tok::Name(n) = &t.tok { Some(n.clone()) } else { None });
            let new = match l.word(0) {
                "if" | "while" | "for" | "with" | "parallel" => Some("if True:".to_string()),
                "elif" => Some("elif True:".into()),
                "except" => Some("except Exception:".into()),
                "def" => name.map(|n| format!("def {n}({}):", param_names(&l.toks).join(", "))),
                k @ ("class" | "struct" | "trait" | "enum") => name.map(|n| format!("{k} {n}:")),
                _ => None,
            };
            if let Some(n) = new {
                (l.start..=l.end).for_each(|k| lines[k as usize - 1].clear());
                lines[l.start as usize - 1] = format!("{ws}{n}");
                return Some(lines.join("\n"));
            }
        }
        if l.is_clause() || l.word(0) == "case" {
            // Fall back to the whole statement the clause belongs to.
            let head = if l.word(0) == "case" { parent(at) } else { lls[..at].iter().rposition(|h| h.level == l.level && !h.is_clause()) };
            at = head?;
            continue;
        }
        if !first && lines[l.start as usize - 1].trim() == "pass" {
            at = parent(at)?;
            continue;
        }
        while region.end < lls.len() && lls[region.end].level == l.level && lls[region.end].is_clause() {
            region.end += 1;
            while region.end < lls.len() && lls[region.end].level > l.level {
                region.end += 1;
            }
        }
        while region.start > 0 && lls[region.start - 1].word(0) == "@" && lls[region.start - 1].level == l.level {
            region.start -= 1;
        }
        if l.word(0) == "@" {
            region.end += 1;
            while region.end < lls.len() && lls[region.end].level > l.level {
                region.end += 1;
            }
        }
        for x in &lls[region.start..region.end.min(lls.len())] {
            bound(&x.toks, lost);
            if x.toks.iter().any(|t| matches!(t.tok, Tok::Op("return" | "yield"))) {
                let mut p = at;
                while let Some(q) = parent(p) {
                    if lls[q].word(0) == "def" {
                        lost.insert(lls[q].word(1).to_string());
                        break;
                    }
                    p = q;
                }
            }
            (x.start..=x.end).for_each(|k| lines[k as usize - 1].clear());
        }
        lines[lls[region.start].start as usize - 1] = format!("{ws}pass");
        return Some(lines.join("\n"));
    }
}

/// Parameter names of a function header, without annotations and defaults.
fn param_names(toks: &[Token]) -> Vec<String> {
    let (mut depth, mut out) = (0, vec![]);
    for (i, t) in toks.iter().enumerate() {
        match &t.tok {
            Tok::Op("(" | "[" | "{") => depth += 1,
            Tok::Op(")" | "]" | "}") => {
                depth -= 1;
                if depth == 0 && matches!(t.tok, Tok::Op(")")) {
                    break;
                }
            }
            Tok::Name(n) if depth == 1 && i > 0 && matches!(toks[i - 1].tok, Tok::Op("(" | "," | "*")) => out.push(n.clone()),
            _ => {}
        }
    }
    out
}

// -------------------------------------------------------------------------------------------- types by position

#[derive(Clone, Copy, PartialEq)]
enum Callee {
    None,
    Inst(InstId),
    Virt(u32),
    Extern(u32),
}

struct Node {
    sp: Span,
    ty: Ty,
    callee: Callee,
}

/// Expressions of the checked bodies by source position.
#[derive(Default)]
struct Types {
    file: u32,
    /// Which locals of the current body were made by the compiler.
    hidden: Vec<bool>,
    nodes: Vec<Node>,
    at: HashMap<(u32, u32, u32), Vec<usize>>,
}

impl Types {
    fn get(&self, sp: Span) -> impl Iterator<Item = &Node> {
        self.at.get(&(sp.line, sp.col, sp.len)).into_iter().flatten().map(|i| &self.nodes[*i])
    }

    /// `up` is the innermost enclosing expression: helpers made by the compiler share its position and are skipped.
    fn expr(&mut self, e: &TE, up: Option<usize>) {
        let callee = match &e.k {
            TX::Call(i, _) | TX::CallItem(i, _, _) | TX::New(Some(i), ..) => Callee::Inst(*i),
            TX::CallVirt(v, _) => Callee::Virt(*v),
            TX::CallExtern(x, _) => Callee::Extern(*x),
            _ => Callee::None,
        };
        if matches!(&e.k, TX::Local(l) if self.hidden.get(*l as usize) == Some(&true)) {
            return;
        }
        let mut me = up.filter(|i| self.nodes[*i].sp == e.sp);
        if let Some(i) = me {
            if self.nodes[i].callee == Callee::None {
                self.nodes[i].callee = callee;
                if self.nodes[i].ty == UNIT {
                    // `[x for x in xs]` appends x under the position of x
                    self.nodes[i].ty = e.ty;
                }
            }
        } else if e.sp.file == self.file {
            // An implicit conversion shows the type of what it converts. A block that first stores `b` of `b?.c` has the
            // position of `b` but the value of the whole.
            let other = match &e.k {
                TX::Num(x) | TX::Some(x) | TX::ItemFn(x, _) => x.sp == e.sp,
                TX::Block(_, x) => x.sp != e.sp,
                _ => false,
            };
            if !other {
                self.nodes.push(Node { sp: e.sp, ty: e.ty, callee });
                let i = self.nodes.len() - 1;
                self.at.entry((e.sp.line, e.sp.col, e.sp.len)).or_default().push(i);
                me = Some(i);
            }
        }
        self.children(e, me);
    }

    fn body(&mut self, b: &[TS], up: Option<usize>) {
        b.iter().for_each(|s| self.stmt(s, up));
    }

    #[allow(unreachable_patterns)]
    fn children(&mut self, e: &TE, up: Option<usize>) {
        let mut all = |v: &[TE]| v.iter().for_each(|x| self.expr(x, up));
        match &e.k {
            TX::MakeItem(_, v) | TX::List(v) | TX::Tuple(v) | TX::Set(v) | TX::Call(_, v) | TX::CallVirt(_, v) | TX::CallExtern(_, v)
            | TX::New(_, v, _) | TX::Variant(_, v) | TX::Op(_, v) => all(v),
            TX::CallItem(_, f, v) | TX::CallFn(f, v) => {
                self.expr(f, up);
                v.iter().for_each(|x| self.expr(x, up));
            }
            TX::Num(a) | TX::Some(a) | TX::Unwrap(a, _) | TX::IsNone(a) | TX::Cast(a, _) | TX::ItemFn(a, _) | TX::EnvGet(a, _, _) | TX::Neg(a)
            | TX::Inv(a) | TX::Not(a) | TX::Truthy(a) | TX::VariantIs(a, _) | TX::VariantField(a, _, _) | TX::Field(a, _, _) | TX::TupleGet(a, _)
            | TX::IsInst(a, _) | TX::Walrus(_, a) | TX::WalrusGlobal(_, a) | TX::Spawn(a) => self.expr(a, up),
            TX::Bin(_, a, b) | TX::Cmp(_, a, b) | TX::And(a, b) | TX::Or(a, b) | TX::Coalesce(a, b) | TX::Index(a, b) => {
                self.expr(a, up);
                self.expr(b, up);
            }
            TX::Cond(a, b, c) => [a, b, c].into_iter().for_each(|x| self.expr(x, up)),
            TX::Dict(v) => v.iter().for_each(|(k, x)| {
                self.expr(k, up);
                self.expr(x, up);
            }),
            TX::Block(b, x) => {
                self.body(b, up);
                self.expr(x, up);
            }
            TX::Slice(a, p) => {
                self.expr(a, up);
                p.iter().flatten().for_each(|x| self.expr(x, up));
            }
            TX::FStr(p) => {
                for x in p {
                    if let FP::Val(x, _, spec) = x {
                        self.expr(x, up);
                        spec.iter().for_each(|s| self.expr(s, up));
                    }
                }
            }
            _ => {}
        }
    }

    #[allow(unreachable_patterns)]
    fn stmt(&mut self, s: &TS, up: Option<usize>) {
        match &s.k {
            SX::Expr(e) | SX::Yield(e) | SX::Return(Some(e)) | SX::Raise(Some(e)) => self.expr(e, up),
            SX::Set(a, b) | SX::Aug(a, _, b) => {
                self.expr(b, up);
                self.expr(a, up);
            }
            SX::If(c, a, b) | SX::While(c, a, b) => {
                self.expr(c, up);
                self.body(a, up);
                self.body(b, up);
            }
            SX::For(src, a, b) => {
                src.iter().flat_map(|s| &s.e).for_each(|e| self.expr(e, up));
                self.body(a, up);
                self.body(b, up);
            }
            SX::ParFor { lo, hi, body, .. } => {
                self.expr(lo, up);
                self.expr(hi, up);
                self.body(body, up);
            }
            SX::Arms(v) => {
                for a in v {
                    self.expr(&a.cond, up);
                    self.body(&a.binds, up);
                    a.guard.iter().for_each(|g| self.expr(g, up));
                    self.body(&a.body, up);
                }
            }
            SX::Try { body, handlers, orelse, finally } => {
                self.body(body, up);
                handlers.iter().for_each(|h| self.body(&h.body, up));
                self.body(orelse, up);
                self.body(finally, up);
            }
            SX::Block(b) => self.body(b, up),
            _ => {}
        }
    }
}

// -------------------------------------------------------------------------------------------- syntax as text

pub fn show_type(t: &TypeExpr) -> String {
    let list = |v: &[TypeExpr]| v.iter().map(show_type).collect::<Vec<_>>().join(", ");
    match &t.kind {
        TK::Name(n, a) if a.is_empty() => n.clone(),
        TK::Name(n, a) => format!("{n}[{}]", list(a)),
        TK::Opt(x) if matches!(x.kind, TK::Fn(..)) => format!("({})?", show_type(x)),
        TK::Opt(x) => format!("{}?", show_type(x)),
        TK::Fn(a, r) if matches!(&r.kind, TK::Name(n, _) if n == "None") => format!("fn({})", list(a)),
        TK::Fn(a, r) => format!("fn({}) -> {}", list(a), show_type(r)),
        TK::Tuple(v) => format!("({}{})", list(v), if v.len() == 1 { "," } else { "" }),
    }
}

/// A default value: literals and names in full, anything longer as `...`.
fn show_value(e: &Expr) -> String {
    match &e.kind {
        EK::Int(v) => v.to_string(),
        EK::Float(v) => format!("{v:?}"),
        EK::Str(s) if s.chars().count() <= 20 => format!("{s:?}"),
        EK::Bool(true) => "True".into(),
        EK::Bool(false) => "False".into(),
        EK::None => "None".into(),
        EK::Name(n) => n.clone(),
        EK::Attr(b, n) => format!("{}.{n}", show_value(b)),
        EK::Un(UnOp::Neg, x) => format!("-{}", show_value(x)),
        EK::List(v) if v.is_empty() => "[]".into(),
        EK::Dict(v) if v.is_empty() => "{}".into(),
        _ => "...".into(),
    }
}

/// `name(a: int, b=1) -> str`; `types` fills in what has no annotation. `skip` leaves out `self`.
fn show_func(f: &FuncDef, skip: usize, types: Option<(&[String], &str)>) -> String {
    let mut ps = vec![];
    for (i, p) in f.params.iter().skip(skip).enumerate() {
        let mut s = format!("{}{}", if p.star { "*" } else { "" }, p.name);
        let known = types.and_then(|t| t.0.get(i)).filter(|t| !t.contains('?') || p.ty.is_some());
        let ty = p.ty.as_ref().map(show_type).or_else(|| known.map(|t| if p.star { t.trim_start_matches("list[").trim_end_matches(']').to_string() } else { t.clone() }));
        if let Some(t) = &ty {
            s.push_str(&format!(": {t}"));
        }
        if let Some(d) = &p.default {
            s.push_str(&if ty.is_some() { format!(" = {}", show_value(d)) } else { format!("={}", show_value(d)) });
        }
        ps.push(s);
    }
    let tp = if f.tparams.is_empty() { String::new() } else { format!("[{}]", f.tparams.join(", ")) };
    let ret = f.ret.as_ref().map(show_type).or_else(|| types.map(|t| t.1.to_string())).filter(|r| r != "None" && r != "?");
    let ret = ret.map(|r| format!(" -> {r}")).unwrap_or_default();
    let words = f.ext.as_ref().filter(|x| x.threadsafe).map(|x| format!(" threadsafe{}", if x.changes.is_empty() { String::new() } else { format!(" changes {}", x.changes.join(", ")) })).unwrap_or_default();
    format!("{}{tp}({}){ret}{words}", f.name, ps.join(", "))
}

fn docstring(body: &[Stmt]) -> Option<String> {
    match &body.first()?.kind {
        SK::Expr(Expr { kind: EK::Str(s), .. }) => {
            Some(s.trim().lines().map(|l| l.trim()).collect::<Vec<_>>().join("\n"))
        }
        _ => None,
    }
}

/// The comment block directly above a definition.
fn comment_above(sp: Span) -> Option<String> {
    let mut out = vec![];
    let mut l = sp.line;
    while l > 1 {
        l -= 1;
        let t = source_line(sp.file, l)?;
        let t = t.trim();
        if t.starts_with('@') && out.is_empty() {
            continue;
        }
        let Some(c) = t.strip_prefix('#') else { break };
        out.push(c.trim_start_matches('#').trim().to_string());
    }
    out.reverse();
    let s = out.join("\n");
    if s.trim().is_empty() { None } else { Some(s) }
}

fn code(s: &str) -> String {
    format!("```cypra\n{s}\n```")
}

// -------------------------------------------------------------------------------------------- names and their meaning

/// A token of interest, including those inside f-strings.
pub struct Tk {
    pub line: u32,
    pub col: u32,
    len: u32,
    /// Name, keyword or punctuation; empty for literals.
    pub text: String,
    pub name: bool,
}

pub fn token_index(file: u32, text: &str) -> Vec<Tk> {
    fn pieces(v: &[FPiece], out: &mut Vec<Tk>) {
        for p in v {
            if let FPiece::Expr { src, span, spec, .. } = p {
                add(tokenize_expr(src, *span).unwrap_or_default(), out);
                pieces(spec, out);
            }
        }
    }
    fn add(v: Vec<Token>, out: &mut Vec<Tk>) {
        for t in v {
            let (text, name) = match &t.tok {
                Tok::Name(n) => (n.clone(), true),
                Tok::Op(o) => (o.to_string(), false),
                Tok::Newline | Tok::Indent | Tok::Dedent | Tok::Eof => continue,
                _ => (String::new(), false),
            };
            out.push(Tk { line: t.span.line, col: t.span.col, len: t.span.len, text, name });
            if let Tok::FStr(p) = &t.tok {
                pieces(p, out);
            }
        }
    }
    let mut out = vec![];
    add(tokenize(file, text).unwrap_or_default(), &mut out);
    out
}

/// Names of one function (or of the module, or of a comprehension).
#[derive(Default)]
struct Scope {
    /// Where each name is first bound, and what binds it.
    names: HashMap<String, (Span, &'static str)>,
    insts: Vec<InstId>,
    /// `global` and `nonlocal` names belong to an outer scope.
    outer: HashSet<String>,
    /// Classes of variables as far as the text tells, for functions that were never instantiated.
    classes: HashMap<String, u32>,
}

enum Member {
    Field(Span, String),
    Method(Rc<FuncDef>),
    Variant(Span, String),
}

struct Resolver {
    c: Checker,
    file: u32,
    m: ModId,
    types: Types,
    insts_of: HashMap<usize, Vec<InstId>>,
    toks: Vec<Tk>,
    /// (first line, last line, level) of the logical lines.
    lines: Vec<(u32, u32, usize)>,
    scopes: Vec<Scope>,
    class: Option<u32>,
    /// Type parameters of the functions and classes around the current place.
    tparams: Vec<String>,
    marks: Vec<Mark>,
    symbols: Vec<Symbol>,
    out_scopes: Vec<Visible>,
    names: Vec<Comp>,
    hovers: HashMap<usize, Arc<str>>,
}

type Pos = (u32, u32);

impl Resolver {
    fn new(p: Prog) -> Resolver {
        let Prog { c, file, m, text, .. } = p;
        let m = m.expect("a parsed module");
        let mut types = Types { file, ..Types::default() };
        let mut insts_of: HashMap<usize, Vec<InstId>> = HashMap::new();
        for (i, inst) in c.insts.iter().enumerate() {
            insts_of.entry(def_key(&inst.def)).or_default().push(i as InstId);
            if inst.module == m {
                types.hidden = inst.body.locals.iter().map(|l| l.name.starts_with('$')).collect();
                types.body(&inst.body.stmts, None);
            }
        }
        let lines = logical_lines(file, &text).unwrap_or_default().iter().map(|l| (l.start, l.end, l.level)).collect();
        Resolver {
            file, m, types, insts_of, toks: token_index(file, &text), lines, scopes: vec![], class: None, tparams: vec![], marks: vec![], symbols: vec![],
            out_scopes: vec![], names: vec![], hovers: HashMap::new(), c,
        }
    }

    /// Last line of the block that starts on this line.
    fn extent(&self, line: u32) -> u32 {
        let Some(i) = self.lines.iter().position(|l| l.0 <= line && line <= l.1) else { return line };
        let mut end = self.lines[i].1;
        for l in &self.lines[i + 1..] {
            if l.2 <= self.lines[i].2 {
                break;
            }
            end = l.1;
        }
        end
    }

    fn show(&self, t: Ty) -> Option<String> {
        let open = self.c.t.open_var(t).is_some_and(|v| !self.c.t.vars[v as usize].int_lit);
        if open { None } else { Some(self.c.t.show(t)) }
    }

    // ------------------------------------------------------------------------------------ tokens

    fn tok_from(&self, p: Pos) -> usize {
        self.toks.partition_point(|t| (t.line, t.col) < p)
    }
    fn tok_span(&self, i: usize) -> Span {
        let t = &self.toks[i];
        Span { file: self.file, line: t.line, col: t.col, len: t.len }
    }
    /// The token of a name whose expression may have been widened by parentheses.
    fn exact(&self, sp: Span, n: &str) -> Span {
        let want = n.chars().count() as u32;
        let i = self.tok_from((sp.line, sp.col));
        match self.toks[i..].iter().take(12).position(|t| t.name && t.text == n) {
            Some(k) => self.tok_span(i + k),
            None => Span { len: want, ..sp },
        }
    }
    /// The first `.name` at or after a position.
    fn attr_tok(&self, from: Pos, n: &str) -> Option<Span> {
        let i = self.tok_from(from);
        (i.max(1)..self.toks.len().min(i + 400)).find(|k| self.toks[*k].name && self.toks[*k].text == n && matches!(self.toks[k - 1].text.as_str(), "." | "?.")).map(|k| self.tok_span(k))
    }
    /// A position after the last inner token of an expression and before anything that follows it.
    fn after(&self, e: &Expr) -> Pos {
        let own = (e.span.line, e.span.col + e.span.len);
        let inner = match &e.kind {
            EK::Attr(b, n) | EK::SafeAttr(b, n) => {
                let p = self.after(b);
                self.attr_tok(p, n).map_or(p, |s| (s.line, s.col + s.len))
            }
            EK::Call(f, a) => a.last().map_or_else(|| self.after(f), |a| self.after(&a.value)),
            EK::Index(_, x) | EK::Unwrap(x) | EK::Walrus(_, x) | EK::Spawn(x) | EK::Star(x) | EK::Not(x) | EK::Un(_, x) | EK::Bin(_, _, x)
            | EK::And(_, x) | EK::Or(_, x) | EK::Coalesce(_, x) | EK::Cond(_, _, x) => self.after(x),
            EK::Slice(b, x, y, z) => self.after(z.as_ref().or(y.as_ref()).or(x.as_ref()).unwrap_or(b)),
            EK::List(v) | EK::Tuple(v) | EK::Set(v) => v.last().map_or(own, |x| self.after(x)),
            EK::Dict(v) => v.last().map_or(own, |x| self.after(&x.1)),
            EK::Cmp(_, v) => v.last().map_or(own, |x| self.after(&x.1)),
            EK::Comp { clauses, .. } => clauses.last().map_or(own, |c| self.after(c.ifs.last().unwrap_or(&c.iter))),
            EK::Lambda(f) => match f.body.as_deref() {
                Some([Stmt { kind: SK::Return(Some(x)), .. }]) => self.after(x),
                _ => own,
            },
            _ => own,
        };
        inner.max(own)
    }

    fn mark(&mut self, sp: Span, hover: Arc<str>, def: Option<Span>, inlay: Option<String>) {
        if sp.file != self.file || sp.len == 0 {
            return;
        }
        let def = def.filter(|d| d.line > 0).map(loc);
        self.marks.push(Mark { line: sp.line, col: sp.col, len: sp.len, hover, def, inlay });
    }

    // ------------------------------------------------------------------------------------ descriptions

    fn inst_types(&self, i: InstId) -> (Vec<String>, String) {
        let inst = &self.c.insts[i as usize];
        (inst.params.iter().map(|p| self.c.t.show(*p)).collect(), self.c.t.show(inst.ret))
    }

    fn skip_self(f: &FuncDef, method: bool) -> usize {
        (method && !f.has_decorator("staticmethod") && !f.params.is_empty()) as usize
    }

    fn func_hover(&mut self, f: &Rc<FuncDef>, call: Callee) -> Arc<str> {
        let method = self.c.classes.iter().position(|c| c.def.methods.iter().any(|m| Rc::ptr_eq(m, f)));
        let skip = Self::skip_self(f, method.is_some());
        let owner = method.map(|c| format!("{}.", self.c.classes[c].def.name)).unwrap_or_default();
        let word = if f.ext.is_some() { "extern def" } else { "def" };
        if let Callee::Inst(i) = call {
            if Rc::ptr_eq(&self.c.insts[i as usize].def, f) {
                let (p, r) = self.inst_types(i);
                return format!("{}{}", code(&format!("{word} {owner}{}", show_func(f, skip, Some((&p, &r))))), self.func_doc(f)).into();
            }
        }
        if let Some(h) = self.hovers.get(&def_key(f)) {
            return h.clone();
        }
        let mut seen: Vec<(Vec<String>, String)> = vec![];
        for i in self.insts_of.get(&def_key(f)).cloned().unwrap_or_default() {
            let t = self.inst_types(i);
            if self.c.insts[i as usize].done && !seen.contains(&t) {
                seen.push(t);
            }
        }
        let one = if seen.len() == 1 { Some((&seen[0].0[..], seen[0].1.as_str())) } else { None };
        let mut s = code(&format!("{word} {owner}{}", show_func(f, skip, one)));
        let open = f.params.iter().skip(skip).any(|p| p.ty.is_none());
        if seen.len() > 1 && open {
            s.push_str("\n\nCompiled for:");
            for (p, r) in seen.iter().take(6) {
                s.push_str(&format!("\n- `({}) -> {r}`", p.join(", ")));
            }
        } else if seen.is_empty() && open && f.body.is_some() {
            s.push_str("\n\nNever called: its parameter types are not known.");
        }
        s.push_str(&self.func_doc(f));
        let s: Arc<str> = s.into();
        self.hovers.insert(def_key(f), s.clone());
        s
    }

    fn func_doc(&self, f: &FuncDef) -> String {
        let d = f.body.as_deref().and_then(docstring).or_else(|| comment_above(f.span));
        d.map(|d| format!("\n\n{d}")).unwrap_or_default()
    }

    fn class_word(k: ClassKind) -> &'static str {
        match k {
            ClassKind::Class => "class",
            ClassKind::Struct => "struct",
            ClassKind::Trait => "trait",
            ClassKind::Enum => "enum",
        }
    }

    fn class_hover(&mut self, c: u32) -> Arc<str> {
        let d = self.c.classes[c as usize].def.clone();
        let key = Rc::as_ptr(&d) as usize;
        if let Some(h) = self.hovers.get(&key) {
            return h.clone();
        }
        let tp = if d.tparams.is_empty() { String::new() } else { format!("[{}]", d.tparams.join(", ")) };
        let bases = if d.bases.is_empty() { String::new() } else { format!("({})", d.bases.iter().map(show_type).collect::<Vec<_>>().join(", ")) };
        let mut s = format!("{} {}{tp}{bases}", Self::class_word(d.kind), d.name);
        for v in d.variants.iter().take(20) {
            s.push_str(&format!("\n    {}", Self::show_variant(v)));
        }
        let mut names = HashSet::new();
        for (n, t) in self.fields_of(c) {
            if names.insert(n.clone()) && names.len() <= 20 {
                s.push_str(&format!("\n    {n}: {t}"));
            }
        }
        let mut s = code(&s);
        if let Some(d) = comment_above(d.span) {
            s.push_str(&format!("\n\n{d}"));
        }
        let s: Arc<str> = s.into();
        self.hovers.insert(key, s.clone());
        s
    }

    fn show_variant(v: &Variant) -> String {
        if v.fields.is_empty() {
            return v.name.clone();
        }
        let f: Vec<String> = v.fields.iter().map(|(n, t)| if n.starts_with('_') { show_type(t) } else { format!("{n}: {}", show_type(t)) }).collect();
        format!("{}({})", v.name, f.join(", "))
    }

    /// Fields with their types: inferred ones when some instance of the class was checked.
    fn fields_of(&self, c: u32) -> Vec<(String, String)> {
        let d = &self.c.classes[c as usize].def;
        let inst = self.c.class_insts.iter().filter(|i| i.def == c).last();
        let mut out: Vec<(String, String)> = vec![];
        if let Some(i) = inst.filter(|_| d.tparams.is_empty()) {
            out.extend(i.fields.iter().map(|f| (f.name.clone(), self.show(f.ty).unwrap_or_else(|| "?".into()))));
            return out;
        }
        for k in self.chain(c).into_iter().rev() {
            for f in &self.c.classes[k as usize].def.fields {
                out.push((f.name.clone(), f.ty.as_ref().map(show_type).unwrap_or_else(|| "?".into())));
            }
        }
        if let Some(i) = inst {
            for f in &i.fields {
                if !out.iter().any(|o| o.0 == f.name) {
                    out.push((f.name.clone(), self.show(f.ty).unwrap_or_else(|| "?".into())));
                }
            }
        }
        out
    }

    /// The class, its parents and its traits.
    fn chain(&self, c: u32) -> Vec<u32> {
        let mut out = vec![c];
        let mut i = 0;
        while i < out.len() {
            let e = &self.c.classes[out[i] as usize];
            for b in &e.def.bases {
                if let TK::Name(n, _) = &b.kind {
                    if let Some(Sym::Class(k)) = self.c.lookup_dotted(e.module, n) {
                        if !out.contains(&k) {
                            out.push(k);
                        }
                    }
                }
            }
            i += 1;
        }
        out
    }

    fn member(&self, c: u32, n: &str) -> Option<Member> {
        for k in self.chain(c) {
            let d = &self.c.classes[k as usize].def;
            if let Some(f) = d.fields.iter().find(|f| f.name == n) {
                let ty = self.fields_of(c).into_iter().find(|x| x.0 == n).map(|x| x.1).unwrap_or_default();
                return Some(Member::Field(f.span, ty));
            }
            if let Some(m) = d.methods.iter().find(|m| m.name == n) {
                return Some(Member::Method(m.clone()));
            }
            if let Some(v) = d.variants.iter().find(|v| v.name == n) {
                return Some(Member::Variant(v.span, format!("{}.{}", d.name, Self::show_variant(v))));
            }
        }
        // `self.x = ...` in __init__
        let i = self.c.class_insts.iter().filter(|i| i.def == c).last()?;
        let f = i.fields.iter().find(|f| f.name == n)?;
        Some(Member::Field(f.span, self.show(f.ty).unwrap_or_else(|| "?".into())))
    }

    fn class_of_type(&self, t: Ty) -> Option<u32> {
        match self.c.t.k(t) {
            TyK::Adt(c, _) => Some(*c),
            TyK::Opt(x) => self.class_of_type(*x),
            _ => None,
        }
    }

    // ------------------------------------------------------------------------------------ names

    /// Types a variable has in the instantiations of its scope.
    fn var_types(&self, scope: usize, n: &str, at: Span, stmt: Option<Span>) -> Vec<String> {
        let mut out: Vec<String> = vec![];
        let mut add = |t: Option<String>| {
            if let Some(t) = t {
                if !out.contains(&t) {
                    out.push(t);
                }
            }
        };
        self.types.get(at).for_each(|x| add(self.show(x.ty)));
        if scope == 0 {
            if out.is_empty() {
                self.c.globals.iter().rev().filter(|g| g.module == self.m && g.name == n).take(1).for_each(|g| {
                    if let Some(t) = self.show(g.ty) {
                        out.push(t);
                    }
                });
            }
            return out;
        }
        if out.is_empty() {
            // comprehension variables are locals of the enclosing function
            let owner = (0..=scope).rev().find(|s| !self.scopes[*s].insts.is_empty()).unwrap_or(0);
            let mut found: Vec<(bool, String)> = vec![];
            for i in &self.scopes[owner].insts {
                for l in &self.c.insts[*i as usize].body.locals {
                    if l.name == n {
                        if let Some(t) = self.show(l.ty) {
                            found.push((l.sp == at || Some(l.sp) == stmt, t));
                        }
                    }
                }
            }
            let near = found.iter().any(|f| f.0);
            for (k, t) in found {
                if (k || !near) && !out.contains(&t) {
                    out.push(t);
                }
            }
        }
        out
    }

    fn var_hover(word: &str, n: &str, types: &[String]) -> Arc<str> {
        let mut s = match types.first() {
            Some(t) => code(&format!("{n}: {t}")),
            None => format!("{}\n\nType not known here.", code(n)),
        };
        if types.len() > 1 {
            s.push_str(&format!("\n\nIn other instantiations: {}", types[1..].iter().take(5).map(|t| format!("`{t}`")).collect::<Vec<_>>().join(", ")));
        }
        if !word.is_empty() {
            s.push_str(&format!("\n\n*{word}*"));
        }
        s.into()
    }

    /// Where a name is defined, unless it is a function, class, module or builtin of the outermost level.
    fn find_local(&self, n: &str) -> Option<usize> {
        for (i, s) in self.scopes.iter().enumerate().rev() {
            if s.names.contains_key(n) && !s.outer.contains(n) {
                return Some(i);
            }
        }
        None
    }

    /// Marks a use or definition of a name. Returns the function it stands for, if any.
    fn name(&mut self, n: &str, sp: Span, call: Callee, stmt: Option<Span>, annotated: bool) -> Option<Rc<FuncDef>> {
        let local = self.find_local(n);
        let sym = if local.unwrap_or(0) == 0 { self.c.lookup(self.m, n) } else { None };
        if let Some(s) = sym.filter(|s| !matches!(s, Sym::Global(g) if self.c.globals[*g as usize].module == self.m)) {
            return self.symbol(&s, n, sp, call);
        }
        if let Some(i) = local {
            let (def, word) = self.scopes[i].names[n];
            let types = self.var_types(i, n, sp, stmt);
            if word == "function" {
                if let Some(f) = self.nested_def(i, def) {
                    let h = self.func_hover(&f, call);
                    self.mark(sp, h, Some(def), None);
                    return Some(f);
                }
            }
            let first = def == sp;
            let inlay = if first && stmt.is_some() && !annotated && n != "_" && !types.is_empty() && types.len() == 1 { Some(types[0].clone()) } else { None };
            let h = Self::var_hover(word, n, &types);
            self.mark(sp, h, Some(def), inlay);
            return None;
        }
        if let Some((_, sig, doc)) = docs::FUNCS.iter().chain(docs::TYPES).find(|d| d.0 == n) {
            self.mark(sp, format!("{}\n\n{doc}", code(sig)).into(), None, None);
        }
        None
    }

    fn nested_def(&self, _scope: usize, at: Span) -> Option<Rc<FuncDef>> {
        self.c.items.iter().find(|i| i.def.span == at).map(|i| i.def.clone())
    }

    fn symbol(&mut self, s: &Sym, n: &str, sp: Span, call: Callee) -> Option<Rc<FuncDef>> {
        match s {
            Sym::Func(f) => {
                let h = self.func_hover(f, call);
                self.mark(sp, h, Some(f.span), None);
                return Some(f.clone());
            }
            Sym::Class(c) => {
                let mut h = self.class_hover(*c);
                let d = self.c.classes[*c as usize].def.clone();
                let init = d.methods.iter().find(|m| m.name == "__init__").cloned();
                if let (Callee::Inst(_), Some(f)) = (call, &init) {
                    let extra = self.func_hover(f, call);
                    h = format!("{h}\n\n{extra}").into();
                }
                self.mark(sp, h, Some(d.span), None);
                return init;
            }
            Sym::Alias(i) => {
                let (m, name, tp, t) = self.c.aliases[*i as usize].clone();
                let tp = if tp.is_empty() { String::new() } else { format!("[{}]", tp.join(", ")) };
                let at = self.c.modules[m].stmts.iter().find(|s| matches!(&s.kind, SK::TypeAlias(x, ..) if *x == name)).map(|s| s.span);
                self.mark(sp, code(&format!("type {name}{tp} = {}", show_type(&t))).into(), at, None);
            }
            Sym::Module(m) => {
                let md = &self.c.modules[*m];
                let (file, name) = (md.file, md.name.clone());
                let head: Vec<String> = (1..30).map_while(|l| source_line(file, l)).map_while(|l| l.trim().strip_prefix('#').map(|x| x.trim().to_string())).collect();
                let doc = if head.is_empty() { String::new() } else { format!("\n\n{}", head.join("\n")) };
                self.mark(sp, format!("{}{doc}", code(&format!("module {name}"))).into(), Some(Span { file, line: 1, col: 1, len: 0 }), None);
            }
            Sym::Global(g) => {
                let g = &self.c.globals[*g as usize];
                let (t, at) = (self.show(g.ty), g.span);
                self.mark(sp, Self::var_hover("module variable", n, &t.into_iter().collect::<Vec<_>>()), Some(at), None);
            }
            Sym::Import(..) => {}
        }
        None
    }

    // ------------------------------------------------------------------------------------ definitions

    fn module(&mut self) {
        let stmts = self.c.modules[self.m].stmts.clone();
        let mut names = HashMap::new();
        self.binds(&stmts, &mut names);
        names.retain(|_, v| v.1 != "function");
        names.values_mut().for_each(|v| v.1 = "module variable");
        let insts = self.c.inits.iter().copied().filter(|i| self.c.insts[*i as usize].module == self.m).last().into_iter().collect();
        self.scopes.push(Scope { names, insts, ..Scope::default() });
        self.stmts(&stmts);
        // what can be named at the outermost level
        let mut all: Vec<Comp> = self.scope_names(0);
        for n in self.c.modules[self.m].names.keys().cloned().collect::<Vec<_>>() {
            let n = n.split('.').next().unwrap().to_string();
            match self.c.lookup(self.m, &n) {
                Some(Sym::Global(g)) if self.c.globals[g as usize].module == self.m => {}
                Some(s) => all.extend(self.comp(&n, &s)),
                None => all.push(Comp { label: n, kind: kind::MODULE, detail: String::new(), doc: String::new() }),
            }
        }
        let p = self.c.prelude;
        for (n, s) in self.c.modules[p].names.clone() {
            if !n.starts_with('_') && !matches!(s, Sym::Global(_)) {
                all.extend(self.comp(&n, &s));
            }
        }
        all.sort_by(|a, b| a.label.cmp(&b.label));
        all.dedup_by(|a, b| a.label == b.label);
        self.names = all;
        self.symbols = self.outline(&stmts);
    }

    fn scope_names(&self, i: usize) -> Vec<Comp> {
        let mut v: Vec<(&String, &(Span, &'static str))> = self.scopes[i].names.iter().collect();
        v.sort_by_key(|x| (x.1 .0.line, x.1 .0.col));
        let mut out = vec![];
        for (n, (sp, word)) in v {
            let k = if *word == "function" { kind::FUNCTION } else { kind::VARIABLE };
            out.push(Comp { label: n.clone(), kind: k, detail: self.var_types(i, n, *sp, None).join(" or "), doc: word.to_string() });
        }
        out
    }

    fn comp(&self, n: &str, s: &Sym) -> Option<Comp> {
        let c = |kind, detail: String, doc: String| Some(Comp { label: n.to_string(), kind, detail, doc });
        match s {
            Sym::Func(f) => c(kind::FUNCTION, show_func(f, 0, None), self.func_doc(f).trim().to_string()),
            Sym::Class(k) => {
                let d = &self.c.classes[*k as usize].def;
                let kind = match d.kind {
                    ClassKind::Class => kind::CLASS,
                    ClassKind::Struct => kind::STRUCT,
                    ClassKind::Trait => kind::INTERFACE,
                    ClassKind::Enum => kind::ENUM,
                };
                let ctor = match d.methods.iter().find(|m| m.name == "__init__") {
                    Some(f) => show_func(f, 1, None).replacen("__init__", &d.name, 1),
                    None if matches!(d.kind, ClassKind::Class | ClassKind::Struct) => {
                        let f: Vec<String> = self.fields_of(*k).into_iter().filter(|f| !f.0.starts_with('_')).map(|(n, t)| format!("{n}: {t}")).collect();
                        format!("{}({})", d.name, f.join(", "))
                    }
                    None => format!("{} {}", Self::class_word(d.kind), d.name),
                };
                c(kind, ctor, comment_above(d.span).unwrap_or_default())
            }
            Sym::Alias(i) => c(kind::CLASS, format!("type {n} = {}", show_type(&self.c.aliases[*i as usize].3)), String::new()),
            Sym::Module(_) => c(kind::MODULE, format!("module {n}"), String::new()),
            Sym::Global(g) => c(kind::VARIABLE, self.show(self.c.globals[*g as usize].ty).unwrap_or_default(), String::new()),
            Sym::Import(..) => None,
        }
    }

    /// First binding of every name in a function body.
    fn binds(&self, body: &[Stmt], out: &mut HashMap<String, (Span, &'static str)>) {
        fn put(out: &mut HashMap<String, (Span, &'static str)>, n: &str, sp: Span, w: &'static str) {
            out.entry(n.to_string()).or_insert((sp, w));
        }
        fn walrus(r: &Resolver, e: &Expr, out: &mut HashMap<String, (Span, &'static str)>) {
            if let EK::Walrus(n, _) = &e.kind {
                put(out, n, r.exact(e.span, n), "variable");
            }
            crate::check::syntax::each_expr(e, &mut |x| walrus(r, x, out));
        }
        for s in body {
            match &s.kind {
                SK::Assign(ts, _) => ts.iter().for_each(|t| self.targets(t, "variable", out)),
                SK::AnnAssign(t, _, _) | SK::AugAssign(t, _, _) => self.targets(t, "variable", out),
                SK::For { target, .. } => self.targets(target, "loop variable", out),
                SK::With(items, _) => items.iter().filter_map(|x| x.1.as_ref()).for_each(|t| self.targets(t, "variable", out)),
                SK::Try { handlers, .. } => {
                    for h in handlers {
                        if let Some(n) = &h.name {
                            put(out, n, self.exact(h.span, n), "caught exception");
                        }
                    }
                }
                SK::Match(_, cases) => {
                    for c in cases {
                        crate::check::syntax::pat_names(&c.pat, &mut |n| {
                            if !self.is_variant(n) {
                                put(out, n, self.exact_far(c.pat.span, n), "captured by a pattern");
                            }
                        });
                    }
                }
                SK::Def(f) => put(out, &f.name, f.span, "function"),
                _ => {}
            }
            let mut subs: Vec<&[Stmt]> = vec![];
            crate::check::syntax::each_part(s, &mut |e| walrus(self, e, out), &mut |b| subs.push(b));
            subs.into_iter().for_each(|b| self.binds(b, out));
        }
    }

    fn exact_far(&self, sp: Span, n: &str) -> Span {
        let i = self.tok_from((sp.line, sp.col));
        match self.toks[i..].iter().take(200).position(|t| t.name && t.text == n) {
            Some(k) => self.tok_span(i + k),
            None => sp,
        }
    }

    fn targets(&self, t: &Expr, w: &'static str, out: &mut HashMap<String, (Span, &'static str)>) {
        match &t.kind {
            EK::Name(n) => {
                out.entry(n.clone()).or_insert((self.exact(t.span, n), w));
            }
            EK::Tuple(v) | EK::List(v) => v.iter().for_each(|x| self.targets(x, w, out)),
            EK::Star(x) => self.targets(x, w, out),
            _ => {}
        }
    }

    /// A bare name in a pattern is a variant when some visible enum has one of that name.
    fn is_variant(&self, n: &str) -> bool {
        self.variant_class(n).is_some()
    }
    fn variant_class(&self, n: &str) -> Option<u32> {
        let has = |c: &&crate::check::ClassEntry| c.def.variants.iter().any(|v| v.name == n);
        let v = &self.c.classes;
        let near = v.iter().position(|c| c.module == self.m && has(&c));
        near.or_else(|| v.iter().position(|c| has(&c))).map(|i| i as u32)
    }

    fn func(&mut self, f: &Rc<FuncDef>) {
        if !f.is_lambda && f.ext.is_none() && f.span.len > 0 && !f.name.starts_with("test ") {
            let h = self.func_hover(f, Callee::None);
            self.mark(f.span, h, Some(f.span), None);
        } else if f.ext.is_some() {
            let h = self.func_hover(f, Callee::None);
            self.mark(f.span, h, Some(f.span), None);
        }
        for (n, sp) in &f.decorators {
            let doc = match n.as_str() {
                "staticmethod" => "A method without `self`, called on the class: `Class.method()`.",
                "property" => "A method that is read like a field, without parentheses.",
                "inline" => "For small functions, and for those that are called with constants: each combination of constant arguments gets a version of its own, in which conditions on them are decided.",
                "noinline" => "The function is always called: no copy of it, and it is not put in the place of its calls.",
                _ => continue,
            };
            self.mark(*sp, format!("{}\n\n{doc}", code(&format!("@{n}"))).into(), None, None);
        }
        let outer_tparams = self.tparams.len();
        self.tparams.extend(f.tparams.iter().cloned());
        f.ret.iter().for_each(|t| self.type_expr(t));
        for p in &f.params {
            p.ty.iter().for_each(|t| self.type_expr(t));
            p.default.iter().for_each(|d| self.expr(d));
        }
        let body = f.body.as_deref().unwrap_or(&[]);
        let mut names: HashMap<String, (Span, &'static str)> = HashMap::new();
        for p in &f.params {
            names.insert(p.name.clone(), (p.span, "parameter"));
        }
        self.binds(body, &mut names);
        let mut outer = crate::check::syntax::global_names(body);
        outer.extend(crate::check::syntax::nonlocal_names(body));
        let insts = self.insts_of.get(&def_key(f)).cloned().unwrap_or_default();
        let mut classes = HashMap::new();
        for p in &f.params {
            if let Some(c) = p.ty.as_ref().and_then(|t| self.class_in_type(t)) {
                classes.insert(p.name.clone(), c);
            }
        }
        self.scopes.push(Scope { names, insts, outer, classes });
        let i = self.scopes.len() - 1;
        for p in &f.params {
            let mut types = self.var_types(i, &p.name, p.span, None);
            if let Some(t) = &p.ty {
                types = vec![if p.star { format!("list[{}]", show_type(t)) } else { show_type(t) }];
            } else if types.is_empty() && self.class.is_some() && f.params.first().is_some_and(|q| q.name == p.name) && !f.is_lambda {
                types = vec![self.c.classes[self.class.unwrap() as usize].def.name.clone()];
            }
            let me = self.class.is_some() && p.name == "self";
            let inlay = if p.ty.is_none() && types.len() == 1 && !me { Some(types[0].clone()) } else { None };
            self.mark(p.span, Self::var_hover("parameter", &p.name, &types), Some(p.span), inlay);
        }
        self.stmts(body);
        let (start, end) = (f.span.line, self.extent(f.span.line));
        let names = self.scope_names(i);
        let reach = self.lines.iter().find(|l| l.0 > end).map_or(u32::MAX, |l| l.0 - 1);
        let indent = self.toks.get(self.tok_from((start, 0))).map_or(0, |t| t.col - 1);
        self.out_scopes.push(Visible { start, end, reach, indent, names });
        self.scopes.pop();
        self.tparams.truncate(outer_tparams);
    }

    /// Class that an annotation such as `Node` or `Node?` names.
    fn class_in_type(&self, t: &TypeExpr) -> Option<u32> {
        match &t.kind {
            TK::Opt(x) => self.class_in_type(x),
            TK::Name(n, _) => match self.c.lookup_dotted(self.m, n) {
                Some(Sym::Class(c)) => Some(c),
                _ => None,
            },
            _ => None,
        }
    }

    fn class(&mut self, d: &Rc<ClassDef>) {
        let Some(id) = self.c.classes.iter().position(|c| Rc::ptr_eq(&c.def, d)) else { return };
        let h = self.class_hover(id as u32);
        self.mark(d.span, h, Some(d.span), None);
        let outer_tparams = self.tparams.len();
        self.tparams.extend(d.tparams.iter().cloned());
        d.bases.iter().for_each(|b| self.type_expr(b));
        let saved = self.class.replace(id as u32);
        for f in &d.fields {
            f.ty.iter().for_each(|t| self.type_expr(t));
            f.default.iter().for_each(|e| self.expr(e));
            let t = self.fields_of(id as u32).into_iter().find(|x| x.0 == f.name).map(|x| x.1);
            self.mark(f.span, Self::var_hover(&format!("field of {}", d.name), &f.name, &t.into_iter().collect::<Vec<_>>()), Some(f.span), None);
        }
        for v in &d.variants {
            for (n, t) in &v.fields {
                self.type_expr(t);
                let i = self.tok_from((v.span.line, v.span.col));
                let k = (i..self.toks.len().min(i + 200)).find(|k| self.toks[*k].name && self.toks[*k].text == *n && self.toks.get(k + 1).is_some_and(|c| c.text == ":"));
                if let Some(k) = k {
                    let sp = self.tok_span(k);
                    self.mark(sp, Self::var_hover(&format!("field of {}.{}", d.name, v.name), n, &[show_type(t)]), Some(sp), None);
                }
            }
            self.mark(v.span, code(&format!("{}.{}", d.name, Self::show_variant(v))).into(), Some(v.span), None);
        }
        d.methods.iter().for_each(|m| self.func(m));
        self.class = saved;
        self.tparams.truncate(outer_tparams);
    }

    // ------------------------------------------------------------------------------------ statements

    fn stmts(&mut self, v: &[Stmt]) {
        v.iter().for_each(|s| self.stmt(s));
    }

    fn stmt(&mut self, s: &Stmt) {
        let sp = s.span;
        match &s.kind {
            SK::Expr(e) | SK::YieldFrom(e) => self.expr(e),
            SK::Return(e) | SK::Raise(e) | SK::Yield(e) => e.iter().for_each(|e| self.expr(e)),
            SK::Assign(ts, v) => {
                self.expr(v);
                ts.iter().for_each(|t| self.target(t, sp, false));
                if let ([Expr { kind: EK::Name(n), .. }], Some(c)) = (&ts[..], self.class_of(v)) {
                    self.scopes.last_mut().unwrap().classes.insert(n.clone(), c);
                }
            }
            SK::AnnAssign(t, ty, v) => {
                self.type_expr(ty);
                v.iter().for_each(|v| self.expr(v));
                self.target(t, sp, true);
            }
            SK::AugAssign(t, _, v) => {
                self.expr(v);
                self.target(t, sp, false);
            }
            SK::If(c, a, b) | SK::While(c, a, b) => {
                self.expr(c);
                self.stmts(a);
                self.stmts(b);
            }
            SK::For { target, iter, body, orelse, .. } => {
                self.expr(iter);
                self.target(target, sp, false);
                self.stmts(body);
                self.stmts(orelse);
            }
            SK::Try { body, handlers, orelse, finally } => {
                self.stmts(body);
                for h in handlers {
                    h.types.iter().for_each(|t| self.type_expr(t));
                    if let Some(n) = &h.name {
                        let at = self.exact(h.span, n);
                        self.name(n, at, Callee::None, Some(h.span), true);
                    }
                    self.stmts(&h.body);
                }
                self.stmts(orelse);
                self.stmts(finally);
            }
            SK::With(items, b) => {
                for (e, t) in items {
                    self.expr(e);
                    t.iter().for_each(|t| self.target(t, sp, false));
                }
                self.stmts(b);
            }
            SK::Match(e, cases) => {
                self.expr(e);
                for c in cases {
                    self.pattern(&c.pat);
                    c.guard.iter().for_each(|g| self.expr(g));
                    self.stmts(&c.body);
                }
            }
            SK::Assert(a, b) => {
                self.expr(a);
                b.iter().for_each(|b| self.expr(b));
            }
            SK::Del(v) => v.iter().for_each(|e| self.expr(e)),
            SK::Global(v) | SK::Nonlocal(v) => {
                for n in v {
                    let at = self.exact(sp, n);
                    self.name(n, at, Callee::None, None, true);
                }
            }
            SK::Def(f) | SK::Test(_, f) => self.func(f),
            SK::Class(d) => self.class(d),
            SK::TypeAlias(n, _, t) => {
                let at = self.exact(sp, n);
                self.name(n, at, Callee::None, None, true);
                self.type_expr(t);
            }
            SK::Import(_) | SK::FromImport(..) => self.import(s),
            SK::Pass | SK::Break | SK::Continue => {}
        }
    }

    /// Names in import statements have no positions in the syntax tree: walk the tokens of the line.
    fn import(&mut self, s: &Stmt) {
        let end = self.lines.iter().find(|l| l.0 <= s.span.line && s.span.line <= l.1).map_or(s.span.line, |l| l.1);
        let first = self.tok_from((s.span.line, s.span.col));
        let last = self.tok_from((end + 1, 0));
        let mut path = String::new();
        let mut start = first;
        let mut from: Option<ModId> = None;
        let mut names = false;
        for i in first..last {
            let t = self.toks[i].text.clone();
            match t.as_str() {
                ";" => break,
                "from" => {}
                "import" if matches!(s.kind, SK::FromImport(..)) => names = true,
                "," | "import" | "as" | "(" | ")" => path.clear(),
                "." => path.push('.'),
                _ if !self.toks[i].name => {}
                _ if names => {
                    // the name (or its alias) in this module
                    let sp = self.tok_span(i);
                    let sym = from.and_then(|m| self.c.lookup_member(m, &t)).or_else(|| self.c.lookup(self.m, &t));
                    if let Some(sym) = sym {
                        self.symbol(&sym, &t, sp, Callee::None);
                    }
                }
                _ => {
                    if path.is_empty() {
                        start = i;
                    }
                    path.push_str(&t);
                    let more = self.toks.get(i + 1).is_some_and(|n| n.text == "." && i + 1 < last);
                    if !more {
                        let id = self.c.modules.iter().position(|m| m.name == path.trim_start_matches('.')).or_else(|| match self.c.lookup(self.m, &path) {
                            Some(Sym::Module(m)) => Some(m),
                            _ => None,
                        });
                        if let Some(m) = id {
                            from = Some(m);
                            for k in start..=i {
                                if self.toks[k].name {
                                    let sp = self.tok_span(k);
                                    self.symbol(&Sym::Module(m), &t, sp, Callee::None);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    fn target(&mut self, t: &Expr, stmt: Span, annotated: bool) {
        match &t.kind {
            EK::Name(n) => {
                let sp = self.exact(t.span, n);
                self.name(n, sp, Callee::None, Some(stmt), annotated);
            }
            EK::Tuple(v) | EK::List(v) => v.iter().for_each(|x| self.target(x, stmt, annotated)),
            EK::Star(x) => self.target(x, stmt, annotated),
            _ => self.expr(t),
        }
    }

    fn pattern(&mut self, p: &Pat) {
        match &p.kind {
            PK::Name(n) => {
                let sp = self.exact(p.span, n);
                match self.variant_class(n) {
                    Some(c) => self.variant_mark(c, n, sp),
                    None => {
                        self.name(n, sp, Callee::None, Some(p.span), true);
                    }
                }
            }
            PK::As(q, n) => {
                self.pattern(q);
                let sp = self.exact_far(p.span, n);
                self.name(n, sp, Callee::None, Some(p.span), true);
            }
            PK::Lit(e) => self.expr(e),
            PK::Ctor { path, args, .. } => {
                let parts: Vec<&str> = path.split('.').collect();
                let mut i = self.tok_from((p.span.line, p.span.col));
                let mut before = String::new();
                for (k, part) in parts.iter().enumerate() {
                    while i < self.toks.len() && self.toks[i].text != *part {
                        i += 1;
                    }
                    if i >= self.toks.len() {
                        break;
                    }
                    let sp = self.tok_span(i);
                    let whole = if before.is_empty() { part.to_string() } else { format!("{before}.{part}") };
                    match self.c.lookup_dotted(self.m, &whole) {
                        Some(s) => {
                            self.symbol(&s, part, sp, Callee::None);
                        }
                        None if k + 1 == parts.len() => {
                            let owner = match self.c.lookup_dotted(self.m, &before) {
                                Some(Sym::Class(c)) => Some(c),
                                _ => self.variant_class(part),
                            };
                            if let Some(c) = owner {
                                self.variant_mark(c, part, sp);
                            }
                        }
                        None => {}
                    }
                    before = whole;
                    i += 1;
                }
                args.iter().for_each(|(_, a)| self.pattern(a));
            }
            PK::Tuple(v) | PK::Or(v) => v.iter().for_each(|q| self.pattern(q)),
            PK::List(v, star) => {
                v.iter().for_each(|q| self.pattern(q));
                if let Some((_, Some(n))) = star {
                    let sp = self.exact_far(p.span, n);
                    self.name(n, sp, Callee::None, Some(p.span), true);
                }
            }
            PK::Wild => {}
        }
    }

    fn variant_mark(&mut self, c: u32, n: &str, sp: Span) {
        if let Some(Member::Variant(at, sig)) = self.member(c, n) {
            self.mark(sp, code(&sig).into(), Some(at), None);
        }
    }

    fn type_expr(&mut self, t: &TypeExpr) {
        match &t.kind {
            TK::Opt(x) => self.type_expr(x),
            TK::Fn(v, r) => {
                v.iter().for_each(|x| self.type_expr(x));
                self.type_expr(r);
            }
            TK::Tuple(v) => v.iter().for_each(|x| self.type_expr(x)),
            TK::Name(n, args) => {
                args.iter().for_each(|x| self.type_expr(x));
                let mut i = self.tok_from((t.span.line, t.span.col));
                let mut before = String::new();
                for part in n.split('.') {
                    while i < self.toks.len() && self.toks[i].line == t.span.line && self.toks[i].text != part {
                        i += 1;
                    }
                    if i >= self.toks.len() || self.toks[i].line != t.span.line {
                        return;
                    }
                    let sp = self.tok_span(i);
                    before = if before.is_empty() { part.to_string() } else { format!("{before}.{part}") };
                    if let Some(s) = self.c.lookup_dotted(self.m, &before) {
                        self.symbol(&s, part, sp, Callee::None);
                    } else if let Some((_, sig, doc)) = docs::TYPES.iter().find(|d| d.0 == part) {
                        self.mark(sp, format!("{}\n\n{doc}", code(sig)).into(), None, None);
                    } else if self.tparams.iter().any(|t| t == part) {
                        self.mark(sp, format!("{}\n\n*type parameter*", code(part)).into(), None, None);
                    }
                    i += 1;
                }
            }
        }
    }

    // ------------------------------------------------------------------------------------ expressions

    fn expr(&mut self, e: &Expr) {
        match &e.kind {
            EK::Name(n) => {
                let sp = self.exact(e.span, n);
                self.name(n, sp, Callee::None, None, true);
            }
            EK::Walrus(n, v) => {
                self.expr(v);
                let sp = self.exact(e.span, n);
                self.name(n, sp, Callee::None, Some(e.span), false);
            }
            EK::Attr(b, n) | EK::SafeAttr(b, n) => {
                self.expr(b);
                self.attr(e, b, n, Callee::None);
            }
            EK::Call(f, args) => {
                let call = self.types.get(e.span).map(|x| x.callee).find(|c| *c != Callee::None).unwrap_or(Callee::None);
                let callee = match &f.kind {
                    EK::Name(n) => {
                        let sp = self.exact(f.span, n);
                        self.name(n, sp, call, None, true)
                    }
                    EK::Attr(b, n) | EK::SafeAttr(b, n) => {
                        self.expr(b);
                        self.attr(f, b, n, call)
                    }
                    EK::Index(b, t) if matches!(&b.kind, EK::Name(n) if self.find_local(n).is_none()) => {
                        let EK::Name(n) = &b.kind else { unreachable!() };
                        let sp = self.exact(b.span, n);
                        if let Some(t) = crate::parser::expr_to_type(t) {
                            self.type_expr(&t);
                        }
                        self.name(n, sp, call, None, true)
                    }
                    _ => {
                        self.expr(f);
                        None
                    }
                };
                for a in args {
                    if let (Some(n), Some(f)) = (&a.name, &callee) {
                        // `name=` stands two tokens before the value
                        let i = self.tok_from((a.value.span.line, a.value.span.col));
                        let k = (i.saturating_sub(3)..i).rev().find(|k| self.toks[*k].name && self.toks[*k].text == *n);
                        if let (Some(k), Some(p)) = (k, f.params.iter().find(|p| p.name == *n)) {
                            let t: Vec<String> = p.ty.iter().map(show_type).collect();
                            let sp = self.tok_span(k);
                            self.mark(sp, Self::var_hover(&format!("parameter of {}", f.name), n, &t), Some(p.span), None);
                        }
                    }
                    self.expr(&a.value);
                }
            }
            EK::Lambda(f) => self.func(f),
            EK::Type(t) => self.type_expr(t),
            EK::Comp { elt, val, clauses, .. } => {
                let mut names = HashMap::new();
                clauses.iter().for_each(|c| self.targets(&c.target, "loop variable", &mut names));
                for (i, c) in clauses.iter().enumerate() {
                    if i == 0 {
                        self.expr(&c.iter);
                        self.scopes.push(Scope { names: std::mem::take(&mut names), ..Scope::default() });
                    } else {
                        self.expr(&c.iter);
                    }
                    self.target(&c.target, c.target.span, true);
                    c.ifs.iter().for_each(|x| self.expr(x));
                }
                self.expr(elt);
                val.iter().for_each(|v| self.expr(v));
                self.scopes.pop();
            }
            _ => {
                let mut subs: Vec<&Expr> = vec![];
                crate::check::syntax::each_expr(e, &mut |x| subs.push(x));
                subs.into_iter().for_each(|x| self.expr(x));
            }
        }
    }

    /// Module that an expression such as `a.b` names.
    fn module_named(&self, e: &Expr) -> Option<ModId> {
        let n = dotted(e)?;
        if self.find_local(n.split('.').next()?).is_some() {
            return None;
        }
        match self.c.lookup(self.m, &n).or_else(|| self.c.lookup_dotted(self.m, &n)) {
            Some(Sym::Module(m)) => Some(m),
            _ => None,
        }
    }
    fn class_named(&self, e: &Expr) -> Option<u32> {
        let s = match &e.kind {
            EK::Name(n) if self.find_local(n).is_none() => self.c.lookup(self.m, n)?,
            EK::Attr(b, n) => self.c.lookup_member(self.module_named(b)?, n)?,
            EK::Index(b, _) => return self.class_named(b),
            _ => return None,
        };
        if let Sym::Class(c) = s { Some(c) } else { None }
    }

    /// Class of the value of an expression.
    fn class_of(&self, b: &Expr) -> Option<u32> {
        if let Some(c) = self.types.get(b.span).find_map(|x| self.class_of_type(x.ty)) {
            return Some(c);
        }
        match &b.kind {
            EK::Name(n) if n == "self" => self.class,
            EK::Name(n) => self.scopes[self.find_local(n)?].classes.get(n).copied(),
            EK::Call(f, a) if a.is_empty() && matches!(&f.kind, EK::Name(n) if n == "super") => {
                let c = self.class?;
                self.chain(c).get(1).copied()
            }
            EK::Call(f, _) => self.class_named(f),
            EK::Unwrap(x) => self.class_of(x),
            _ => None,
        }
    }

    fn attr(&mut self, e: &Expr, b: &Expr, n: &str, call: Callee) -> Option<Rc<FuncDef>> {
        let sp = self.attr_tok(self.after(b), n)?;
        if let Some(m) = self.module_named(b) {
            let s = self.c.lookup_member(m, n)?;
            return self.symbol(&s, n, sp, call);
        }
        let owner = self.class_named(b).or_else(|| self.class_of(b));
        if let Some(c) = owner {
            return match self.member(c, n)? {
                Member::Method(f) => {
                    let h = self.func_hover(&f, call);
                    self.mark(sp, h, Some(f.span), None);
                    Some(f)
                }
                Member::Variant(at, sig) => {
                    self.mark(sp, code(&sig).into(), Some(at), None);
                    None
                }
                Member::Field(at, t) => {
                    let mut types: Vec<String> = vec![];
                    for x in self.types.get(e.span) {
                        types.extend(self.show(x.ty).filter(|t| !types.contains(t)));
                    }
                    if types.is_empty() && !t.is_empty() {
                        types.push(t);
                    }
                    let class = self.c.classes[c as usize].def.name.clone();
                    self.mark(sp, Self::var_hover(&format!("field of {class}"), n, &types), Some(at), None);
                    None
                }
            };
        }
        let t = self.types.get(b.span).map(|x| x.ty).next()?;
        if let Some(c) = self.builtin_members(t).into_iter().find(|c| c.label == n) {
            self.mark(sp, format!("{}\n\n{}", code(&c.detail), c.doc).into(), None, None);
        }
        None
    }

    /// Methods of a built-in type with its type arguments filled in.
    fn builtin_members(&self, t: Ty) -> Vec<Comp> {
        let show = |t: Ty| self.show(t).unwrap_or_else(|| "?".into());
        let (name, subs): (&str, Vec<(&str, String)>) = match self.c.t.k(t) {
            TyK::Str => ("str", vec![]),
            TyK::List(x) => ("list", vec![("T", show(*x))]),
            TyK::Set(x) => ("set", vec![("T", show(*x))]),
            TyK::Dict(k, v) => ("dict", vec![("K", show(*k)), ("V", show(*v))]),
            TyK::File => ("File", vec![]),
            TyK::Task(x) => ("Task", vec![("T", show(*x))]),
            TyK::Chan(x) => ("Channel", vec![("T", show(*x))]),
            TyK::F64 => ("float", vec![]),
            TyK::Opt(x) => return self.builtin_members(*x),
            _ if self.c.t.is_int(t) => ("int", vec![]),
            _ => return vec![],
        };
        let bytes = matches!(self.c.t.k(t), TyK::List(x) if self.c.t.sh(*x) == U8);
        docs::METHODS
            .iter()
            .filter(|m| m.0 == name && (m.1 != "decode" || bytes))
            .map(|m| Comp { label: m.1.into(), kind: kind::METHOD, detail: docs::fill(m.2, &subs), doc: m.3.into() })
            .collect()
    }

    /// Fields and methods of an instance, or what can be reached through the class name.
    fn class_members(&self, c: u32, of_class: bool) -> Vec<Comp> {
        let mut out: Vec<Comp> = vec![];
        let mut add = |c: Comp| {
            if !out.iter().any(|o| o.label == c.label) {
                out.push(c);
            }
        };
        if !of_class {
            for (n, t) in self.fields_of(c) {
                if !n.starts_with("__") && n != "_loc" && n != "_detail" {
                    add(Comp { label: n, kind: kind::FIELD, detail: t, doc: String::new() });
                }
            }
        }
        for k in self.chain(c) {
            let d = &self.c.classes[k as usize].def;
            if of_class {
                for v in &d.variants {
                    add(Comp { label: v.name.clone(), kind: kind::VARIANT, detail: format!("{}.{}", d.name, Self::show_variant(v)), doc: String::new() });
                }
            }
            for m in &d.methods {
                if (m.name.starts_with("__") && !of_class) || (of_class && !m.has_decorator("staticmethod")) {
                    continue;
                }
                let kind = if m.has_decorator("property") { kind::PROPERTY } else { kind::METHOD };
                let one = self.insts_of.get(&def_key(m)).filter(|v| v.len() == 1).map(|v| self.inst_types(v[0]));
                let sig = show_func(m, Self::skip_self(m, true), one.as_ref().map(|t| (&t.0[..], t.1.as_str())));
                add(Comp { label: m.name.clone(), kind, detail: sig, doc: self.func_doc(m).trim().to_string() });
            }
        }
        out
    }

    fn members_of_type(&self, t: Ty) -> Vec<Comp> {
        match self.class_of_type(t) {
            Some(c) => self.class_members(c, false),
            None => self.builtin_members(t),
        }
    }

    fn module_members(&self, m: ModId) -> Vec<Comp> {
        let mut out = vec![];
        for (n, _) in self.c.modules[m].names.iter().filter(|(n, _)| !n.starts_with('_') && !n.contains('.')) {
            if let Some(s) = self.c.lookup(m, n) {
                // what the module itself imports is not part of its interface
                if !matches!(s, Sym::Module(_)) {
                    out.extend(self.comp(n, &s));
                }
            }
        }
        out.sort_by(|a, b| a.label.cmp(&b.label));
        out
    }

    // ------------------------------------------------------------------------------------ outline

    fn outline(&self, stmts: &[Stmt]) -> Vec<Symbol> {
        let mut out: Vec<Symbol> = vec![];
        let mut vars = HashSet::new();
        let sym = |name: &str, detail: String, kind: usize, sp: Span, end: u32| Symbol { name: name.into(), detail, kind, line: sp.line, col: sp.col, len: sp.len, end, children: vec![] };
        for s in stmts {
            match &s.kind {
                SK::Def(f) => out.push(sym(&f.name, show_func(f, 0, None).split_off(f.name.len()), 12, f.span, self.extent(s.span.line))),
                SK::Test(n, f) => out.push(sym(&format!("test \"{n}\""), String::new(), 24, f.span, self.extent(s.span.line))),
                SK::TypeAlias(n, _, t) => out.push(sym(n, show_type(t), 26, self.exact(s.span, n), s.span.line)),
                SK::Class(d) => {
                    let k = match d.kind {
                        ClassKind::Class => 5,
                        ClassKind::Struct => 23,
                        ClassKind::Trait => 11,
                        ClassKind::Enum => 10,
                    };
                    let mut c = sym(&d.name, Self::class_word(d.kind).into(), k, d.span, self.extent(s.span.line));
                    for f in &d.fields {
                        c.children.push(sym(&f.name, f.ty.as_ref().map(show_type).unwrap_or_default(), 8, f.span, f.span.line));
                    }
                    for v in &d.variants {
                        c.children.push(sym(&v.name, Self::show_variant(v).split_off(v.name.len()), 22, v.span, v.span.line));
                    }
                    for m in &d.methods {
                        let k = if m.name == "__init__" { 9 } else { 6 };
                        c.children.push(sym(&m.name, show_func(m, Self::skip_self(m, true), None).split_off(m.name.len()), k, m.span, self.extent(m.span.line)));
                    }
                    c.children.sort_by_key(|x| (x.line, x.col));
                    out.push(c);
                }
                SK::Assign(..) | SK::AnnAssign(..) => {
                    let mut names = HashMap::new();
                    match &s.kind {
                        SK::Assign(ts, _) => ts.iter().for_each(|t| self.targets(t, "", &mut names)),
                        SK::AnnAssign(t, ..) => self.targets(t, "", &mut names),
                        _ => {}
                    }
                    let mut names: Vec<_> = names.into_iter().collect();
                    names.sort_by_key(|n| n.1 .0.col);
                    for (n, (sp, _)) in names {
                        if vars.insert(n.clone()) {
                            let t = self.var_types(0, &n, sp, Some(s.span)).join(" or ");
                            out.push(sym(&n, t, 13, sp, sp.line.max(self.extent(s.span.line))));
                        }
                    }
                }
                _ => {}
            }
        }
        out
    }
}

fn dotted(e: &Expr) -> Option<String> {
    match &e.kind {
        EK::Name(n) => Some(n.clone()),
        EK::Attr(b, n) => Some(format!("{}.{n}", dotted(b)?)),
        _ => None,
    }
}

// -------------------------------------------------------------------------------------------- completion after '.'

/// The expression that ends just before column `dot` (0-based) of a line: `f(a[1]).b` in `x = f(a[1]).b.`.
pub fn receiver(line: &[char], dot: usize) -> Option<(usize, usize)> {
    let mut i = dot;
    while i > 0 && line[i - 1] == ' ' {
        i -= 1;
    }
    let end = i;
    let word = |c: char| c.is_alphanumeric() || c == '_';
    loop {
        if i == 0 {
            break;
        }
        let c = line[i - 1];
        match c {
            '!' => {
                i -= 1;
                continue;
            }
            ')' | ']' | '}' => {
                let mut depth = 0;
                loop {
                    if i == 0 {
                        return None;
                    }
                    i -= 1;
                    match line[i] {
                        ')' | ']' | '}' => depth += 1,
                        '(' | '[' | '{' => {
                            depth -= 1;
                            if depth == 0 {
                                break;
                            }
                        }
                        q @ ('"' | '\'') => {
                            while i > 0 && line[i - 1] != q {
                                i -= 1;
                            }
                            i = i.checked_sub(1)?;
                        }
                        _ => {}
                    }
                }
                if i > 0 && (word(line[i - 1]) || matches!(line[i - 1], ')' | ']' | '!')) {
                    continue; // call or index: its target belongs to the expression
                }
            }
            '"' | '\'' => {
                i -= 1;
                while i > 0 && line[i - 1] != c {
                    i -= 1;
                }
                i = i.checked_sub(1)?;
                while i > 0 && matches!(line[i - 1], 'r' | 'f' | 'b') {
                    i -= 1;
                }
            }
            c if word(c) => {
                while i > 0 && word(line[i - 1]) {
                    i -= 1;
                }
            }
            _ => break,
        }
        if i > 0 && line[i - 1] == '.' {
            i -= 1;
            if i > 0 && line[i - 1] == '?' {
                i -= 1;
            }
            continue;
        }
        break;
    }
    let text: String = line[i..end].iter().collect();
    if text.is_empty() || text.chars().all(|c| c.is_ascii_digit() || c == '_') { None } else { Some((i, end)) }
}

const PROBE: &str = "probe__";

/// Members of the expression before the '.' at `dot` (0-based column); the text after it is being typed.
pub fn members_at(path: &str, text: &str, line: u32, dot: usize) -> Vec<Comp> {
    let mut lines: Vec<String> = text.split('\n').map(|l| l.trim_end_matches('\r').to_string()).collect();
    let Some(l) = lines.get(line as usize - 1).map(|l| l.chars().collect::<Vec<char>>()) else { return vec![] };
    let Some((start, end)) = receiver(&l, dot) else { return vec![] };
    let recv: String = l[start..end].iter().collect();
    // First try: the line without the '.', in place.
    let mut tail = dot + 1;
    while tail < l.len() && (l[tail].is_alphanumeric() || l[tail] == '_') {
        tail += 1;
    }
    let before: String = l[..end].iter().collect();
    let after: String = l[tail.min(l.len())..].iter().collect();
    lines[line as usize - 1] = format!("{before}{after}");
    let p = recover(path, &lines.join("\n"));
    let sp = Span { file: p.file, line, col: start as u32 + 1, len: (end - start) as u32 };
    if p.m.is_some() {
        let mut r = Resolver::new(p);
        let known: Vec<Ty> = r.types.get(sp).map(|n| n.ty).collect();
        for t in known {
            let v = r.members_of_type(t);
            if !v.is_empty() {
                return v;
            }
        }
        if let Some(v) = named_members(&mut r, &recv, line) {
            return v;
        }
    }
    // Second try: the statement replaced by an assignment.
    let ws: String = l.iter().take_while(|c| c.is_whitespace()).collect();
    let (mut first, mut last) = (line as usize - 1, line as usize - 1);
    let orig: Vec<&str> = text.split('\n').collect();
    let width = |s: &str| s.chars().take_while(|c| c.is_whitespace()).count();
    let mut ws = ws;
    if let Some(s) = statement_start(text, line) {
        first = s as usize - 1;
        ws = orig[first].chars().take_while(|c| c.is_whitespace()).collect();
    }
    let base = width(&ws);
    while last + 1 < orig.len() && (orig[last + 1].trim().is_empty() || width(orig[last + 1]) > base) {
        last += 1; // the body, if this is the header of a block
    }
    let mut lines: Vec<String> = orig.iter().map(|l| l.trim_end_matches('\r').to_string()).collect();
    lines[first..=last].iter_mut().for_each(|l| l.clear());
    lines[first] = format!("{ws}{PROBE} = {recv}");
    let p = recover(path, &lines.join("\n"));
    if p.m.is_none() {
        return vec![];
    }
    let mut r = Resolver::new(p);
    let mut found: Vec<Ty> = r.c.insts.iter().flat_map(|i| &i.body.locals).filter(|l| l.name == PROBE).map(|l| l.ty).collect();
    found.extend(r.c.globals.iter().filter(|g| g.name == PROBE).map(|g| g.ty));
    for t in found {
        let v = r.members_of_type(t);
        if !v.is_empty() {
            return v;
        }
    }
    if let Some(v) = named_members(&mut r, &recv, line) {
        return v;
    }
    // Nothing is known: offer the members of the classes of this file.
    let mut out: Vec<Comp> = vec![];
    for c in 0..r.c.classes.len() {
        if r.c.classes[c].module == r.m {
            for m in r.class_members(c as u32, false) {
                if !out.iter().any(|o| o.label == m.label) {
                    out.push(m);
                }
            }
        }
    }
    out
}

/// First line of the logical line that contains `line`, judged from the text before it.
fn statement_start(text: &str, line: u32) -> Option<u32> {
    let (mut depth, mut start) = (0i32, 1);
    let mut quote: Option<(char, bool)> = None;
    for (i, l) in text.split('\n').enumerate() {
        let n = i as u32 + 1;
        let head = l.trim_start();
        let keyword = ["def ", "class ", "import ", "from ", "return ", "if ", "for ", "while ", "struct ", "enum ", "trait ", "test "];
        if quote.is_none() && (depth <= 0 || keyword.iter().any(|k| head.starts_with(k))) {
            depth = 0;
            start = n;
        }
        if n == line {
            return Some(start);
        }
        let v: Vec<char> = l.chars().collect();
        let mut k = 0;
        while k < v.len() {
            let c = v[k];
            let three = |k: usize, q: char| v.get(k + 1) == Some(&q) && v.get(k + 2) == Some(&q);
            match quote {
                Some((q, triple)) => {
                    if c == '\\' {
                        k += 1;
                    } else if c == q && (!triple || three(k, q)) {
                        k += if triple { 2 } else { 0 };
                        quote = None;
                    }
                }
                None => match c {
                    '#' => break,
                    '"' | '\'' => {
                        let t = three(k, c);
                        k += if t { 2 } else { 0 };
                        quote = Some((c, t));
                    }
                    '(' | '[' | '{' => depth += 1,
                    ')' | ']' | '}' => depth -= 1,
                    _ => {}
                },
            }
            k += 1;
        }
        if quote.is_some_and(|q| !q.1) {
            quote = None;
        }
        if v.last() == Some(&'\\') && depth == 0 {
            depth = 0;
        }
    }
    None
}

/// Members of a module, a class, `self`, or a parameter whose function was never instantiated.
fn named_members(r: &mut Resolver, recv: &str, line: u32) -> Option<Vec<Comp>> {
    let stmts = r.c.modules[r.m].stmts.clone();
    // the class and functions around this line
    let mut funcs: Vec<(Rc<FuncDef>, Option<u32>)> = vec![];
    fn around(r: &Resolver, v: &[Stmt], line: u32, out: &mut Vec<(Rc<FuncDef>, Option<u32>)>) {
        for s in v {
            match &s.kind {
                SK::Def(f) | SK::Test(_, f) if s.span.line <= line && line <= r.extent(f.span.line) => {
                    out.push((f.clone(), None));
                    around(r, f.body.as_deref().unwrap_or(&[]), line, out);
                }
                SK::Class(d) => {
                    let id = r.c.classes.iter().position(|c| Rc::ptr_eq(&c.def, d)).map(|i| i as u32);
                    for f in &d.methods {
                        if f.span.line <= line && line <= r.extent(f.span.line) {
                            out.push((f.clone(), id));
                            around(r, f.body.as_deref().unwrap_or(&[]), line, out);
                        }
                    }
                }
                _ => {
                    let mut subs: Vec<&[Stmt]> = vec![];
                    crate::check::syntax::each_part(s, &mut |_| {}, &mut |b| subs.push(b));
                    subs.into_iter().for_each(|b| around(r, b, line, out));
                }
            }
        }
    }
    around(r, &stmts, line, &mut funcs);
    for (f, class) in funcs.iter().rev() {
        if let (Some(c), Some(p)) = (class, f.params.first()) {
            if p.name == recv && !f.has_decorator("staticmethod") {
                return Some(r.class_members(*c, false));
            }
        }
        // `recv = Class(...)` in a function that was never instantiated
        let mut made = None;
        fn constructed(v: &[Stmt], recv: &str, out: &mut Option<Expr>) {
            for s in v {
                if let SK::Assign(ts, Expr { kind: EK::Call(f, _), .. }) = &s.kind {
                    if matches!(&ts[..], [Expr { kind: EK::Name(n), .. }] if n == recv) {
                        *out = Some((**f).clone());
                    }
                }
                let mut subs: Vec<&[Stmt]> = vec![];
                crate::check::syntax::each_part(s, &mut |_| {}, &mut |b| subs.push(b));
                subs.into_iter().for_each(|b| constructed(b, recv, out));
            }
        }
        constructed(f.body.as_deref().unwrap_or(&[]), recv, &mut made);
        if let Some(c) = made.and_then(|e| r.class_named(&e)) {
            return Some(r.class_members(c, false));
        }
        if let Some(p) = f.params.iter().find(|p| p.name == recv) {
            let t = p.ty.as_ref()?;
            let ty = r.c.resolve_type(t, r.m, &HashMap::new()).ok()?;
            return Some(r.members_of_type(ty));
        }
    }
    let sym = r.c.lookup(r.m, recv).or_else(|| r.c.lookup_dotted(r.m, recv));
    match sym {
        Some(Sym::Module(m)) => Some(r.module_members(m)),
        Some(Sym::Class(c)) => Some(r.class_members(c, true)),
        _ if recv == "super()" => {
            let c = funcs.iter().rev().find_map(|f| f.1)?;
            let parent = *r.chain(c).get(1)?;
            Some(r.class_members(parent, false))
        }
        _ => None,
    }
}

/// Signature of a function, class or type of the program, for `cypra repl`. None for anything else.
pub fn describe(path: &str, text: &str, name: &str) -> Option<String> {
    if !name.chars().all(|c| c.is_alphanumeric() || matches!(c, '_' | '.')) {
        return None;
    }
    let p = recover(path, text);
    p.m?;
    let mut r = Resolver::new(p);
    let sym = r.c.lookup(r.m, name).or_else(|| r.c.lookup_dotted(r.m, name));
    let h = match sym {
        Some(Sym::Func(f)) => r.func_hover(&f, Callee::None),
        Some(Sym::Class(c)) => r.class_hover(c),
        None => docs::FUNCS.iter().chain(docs::TYPES).find(|d| d.0 == name).map(|d| format!("{}\n\n{}", d.1, d.2).into())?,
        _ => return None,
    };
    Some(h.replace("```cypra\n", "").replace("\n```", "").replace("\n\n", "\n"))
}

/// Public names of a module, for `from m import `.
pub fn exports(path: &str, module: &str) -> Vec<Comp> {
    let (c, _) = crate::driver::check_partial(path, format!("import {module} as probe__\n"));
    let base = c.modules.iter().position(|m| m.name == "__main__");
    let Some(m) = base else { return vec![] };
    let file = c.modules[m].file;
    let r = Resolver::new(Prog { c, file, m: Some(m), text: String::new(), diags: vec![] });
    match r.c.lookup(m, PROBE) {
        Some(Sym::Module(k)) => r.module_members(k),
        _ => vec![],
    }
}
