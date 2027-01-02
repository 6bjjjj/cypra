//! Texts that are put together from pieces. The operands of an f-string or a sum of texts, the elements of a `join` over a comprehension, `chr(x)`
//! and `str(n)` in them are written where they belong, into the buffer of the whole text (CySB), without becoming objects first.
use super::stmts::deep;
use super::*;
use crate::ast::BinOp;

/// A list that is never made: its elements are written into a buffer
#[derive(Clone)]
pub struct Join {
    /// C expression of the CySB
    sb: String,
    /// C variable: there was an element before, and what comes between them
    more: Option<(String, Sep)>,
}
#[derive(Clone)]
enum Sep {
    Text(String),
    Var(String),
}

/// C functions of the library that return a text, and those that write it to the end of a buffer instead
const WRITERS: &[(&str, &str)] = &[("cyh_escape", "cyh_escape_into")];

/// A piece of a text that is no work to make
enum Done<'a> {
    Lit(&'a str),
    Text(&'a TE),
}

impl Gen<'_> {
    /// The operands of a sum of texts, in order
    pub fn text_parts<'a>(&self, e: &'a TE, out: &mut Vec<&'a TE>) {
        match &e.k {
            TX::Bin(BinOp::Add, a, b) if !self.is_ready(e) => {
                self.text_parts(a, out);
                self.text_parts(b, out);
            }
            _ => out.push(e),
        }
    }
    /// Would the value of `e` be put together, so that writing it into a buffer saves an object?
    pub fn is_built(&self, e: &TE) -> bool {
        match &e.k {
            _ if self.is_ready(e) => false,
            TX::FStr(_) | TX::Op("chr", _) => true,
            TX::Bin(BinOp::Add, ..) => self.c.t.sh(e.ty) == STR,
            TX::Cond(_, a, b) => self.is_built(a) || self.is_built(b),
            TX::Op("str.join", v) => self.join_parts(&v[1]).is_some(),
            TX::Block(..) => self.text_block(e).is_some_and(|(_, r)| self.is_built(r)),
            _ => self.shown(e).is_some_and(|(x, repr)| repr || self.c.t.sh(x.ty) != STR),
        }
    }

    /// Statements that write the text `e` to the end of the buffer `sb`. Its parts are evaluated in Python's order, each one just before it is
    /// written.
    pub fn piece(&mut self, o: &mut String, sb: &str, e: &TE) {
        match &e.k {
            _ if self.is_ready(e) => {
                let x = self.ex(e);
                write!(o, "cy_sb_str({sb}, {x}); ").unwrap();
            }
            TX::Str(l) if l.is_empty() => {}
            TX::Str(l) => o.push_str(&self.literal(sb, l)),
            TX::Bin(BinOp::Add, a, b) => {
                self.piece(o, sb, a);
                self.piece(o, sb, b);
            }
            TX::FStr(p) => {
                for x in p {
                    match x {
                        FP::Lit(l) if l.is_empty() => {}
                        FP::Lit(l) => o.push_str(&self.literal(sb, l)),
                        FP::Val(v, false, None) if self.c.t.sh(v.ty) == STR => self.piece(o, sb, v),
                        FP::Val(v, repr, spec) => {
                            let y = self.ex(v);
                            match spec {
                                Some(sp) => self.fmt_spec(o, sb, v, &y, *repr, sp),
                                None => write!(o, "{} ", self.show(v.ty, sb, &y, *repr)).unwrap(),
                            }
                        }
                    }
                }
            }
            TX::Cond(c, a, b) if self.is_built(e) => {
                let c = self.ex(c);
                write!(o, "if ({c}) {{ ").unwrap();
                self.piece(o, sb, a);
                o.push_str("} else { ");
                self.piece(o, sb, b);
                o.push_str("} ");
            }
            TX::Op("chr", v) => {
                let (x, loc) = (self.ex(&v[0]), self.loc(e.sp));
                write!(o, "{{ const i64 c_ = {x}; cy_sb_chr({sb}, c_, {loc}); }} ").unwrap();
            }
            TX::Op("str.join", v) if self.is_built(e) => self.join_piece(o, sb, &v[0], &v[1]),
            TX::Block(b, r) if self.is_built(e) => {
                o.push_str("{ ");
                self.f.inner += 1; // these statements are part of an expression
                self.block(o, b);
                self.f.inner -= 1;
                self.piece(o, sb, r);
                o.push_str("} ");
            }
            TX::Slice(_, [_, _, None]) if self.c.t.sh(e.ty) == STR => {
                let x = self.text_slice(e, |x| format!("bg_sb_slice({sb}, {x})")).expect("a slice of a text");
                write!(o, "{x}; ").unwrap();
            }
            TX::Call(..) | TX::CallExtern(..) if self.writer(e).is_some() => {
                let (i, args, w) = self.writer(e).expect("a function that writes");
                self.use_extern(i);
                let at = self.header_of[&self.c.externs[i as usize].def.name];
                self.header_of.insert(w.into(), at);
                let x = self.seq_all(args, |_, x| format!("{w}({sb}, {})", x.join(", ")));
                write!(o, "{x}; ").unwrap();
            }
            _ => match self.shown(e) {
                Some((v, false)) if self.c.t.sh(v.ty) == STR => self.piece(o, sb, v),
                Some((v, repr)) => {
                    let x = self.ex(v);
                    write!(o, "{} ", self.show(v.ty, sb, &x, repr)).unwrap();
                }
                None => {
                    let x = self.ex(e);
                    write!(o, "cy_sb_str({sb}, {x}); ").unwrap();
                }
            },
        }
    }
    /// A call of one of the WRITERS, also through a function that does nothing else: `def escape(s, quote = True): return cyh_escape(s, quote)`
    fn writer<'a>(&self, e: &'a TE) -> Option<(u32, &'a [TE], &'static str)> {
        let named = |i: u32| {
            let d = &self.c.externs[i as usize].def;
            WRITERS.iter().find(|w| w.0 == d.name && d.ext.as_ref().is_some_and(|x| x.header.is_some())).map(|w| w.1)
        };
        match &e.k {
            TX::CallExtern(i, a) => Some((*i, a, named(*i)?)),
            TX::Call(c, a) => {
                let b = &self.c.insts[*c as usize].body;
                let [TS { k: SX::Return(Some(TE { k: TX::CallExtern(i, v), .. })), .. }] = &b.stmts[..] else { return None };
                let through = v.len() == a.len() && b.params.len() == a.len() && v.iter().zip(&b.params).all(|(x, p)| matches!(x.k, TX::Local(l) if l == *p));
                through.then_some((*i, &a[..], named(*i)?))
            }
            _ => None,
        }
    }
    /// Short texts are written in one or two words, except by `print`: a call is smaller, and the output takes longer than that anyway.
    fn literal(&self, sb: &str, l: &str) -> String {
        if l.len() > 16 || self.f.printing {
            return format!("cy_sb_lit({sb}, {}, {}); ", c_str(l), l.len());
        }
        let zeros = (if l.len() <= 8 { 8 } else { 16 }) - l.len();
        format!("cy_sb_put({sb}, {}{}\", {}); ", c_str(l).strip_suffix('"').unwrap(), "\\000".repeat(zeros), l.len())
    }
    /// `end` is a C expression made of the buffer `sb` that holds `parts` one after the other.
    pub fn built_as(&mut self, parts: &[&TE], end: &str) -> String {
        let s = self.tmp();
        let mut o = format!("({{ CySB {s}; cy_sb_init(&{s}); ");
        parts.iter().for_each(|p| self.piece(&mut o, &format!("&{s}"), p));
        o + &format!("{end}(&{s}); }})")
    }
    pub fn built(&mut self, parts: &[&TE]) -> String {
        self.join_finished(parts).unwrap_or_else(|| self.built_as(parts, "cy_sb_finish"))
    }
    /// The pieces of a text when all of them are texts already, like `'"' + s + '"'` and `f"{key}={value}"`: false when one has to be made.
    fn finished<'a>(&self, e: &'a TE, out: &mut Vec<Done<'a>>) -> bool {
        match &e.k {
            _ if self.is_ready(e) => out.push(Done::Text(e)), // its value is in a variable
            TX::Str(l) => out.push(Done::Lit(l)),
            TX::Bin(BinOp::Add, a, b) if self.c.t.sh(e.ty) == STR => return self.finished(a, out) && self.finished(b, out),
            TX::FStr(p) => {
                return p.iter().all(|x| match x {
                    FP::Lit(l) => {
                        out.push(Done::Lit(l));
                        true
                    }
                    FP::Val(v, false, None) if self.c.t.sh(v.ty) == STR => self.finished(v, out),
                    FP::Val(..) => false,
                })
            }
            _ if self.is_built(e) => return false,
            _ => match self.shown(e) {
                Some((v, false)) if self.c.t.sh(v.ty) == STR => return self.finished(v, out),
                Some(_) => return false,
                None => out.push(Done::Text(e)),
            },
        }
        true
    }
    /// Three to six finished texts need no buffer. They are evaluated in Python's order.
    fn join_finished(&mut self, parts: &[&TE]) -> Option<String> {
        let mut v = vec![];
        if !parts.iter().all(|p| self.finished(p, &mut v)) {
            return None;
        }
        v.retain(|r| !matches!(r, Done::Lit(l) if l.is_empty()));
        if !(3..=6).contains(&v.len()) || !v.iter().any(|r| matches!(r, Done::Text(_))) {
            return None;
        }
        let (mut o, mut names) = ("({ ".to_string(), vec![]);
        for r in &v {
            names.push(match r {
                Done::Lit(l) => self.str_lit(l),
                Done::Text(e) => {
                    let (x, t) = (self.ex(e), self.tmp());
                    write!(o, "const CyS {t} = {x}; ").unwrap();
                    t
                }
            });
        }
        Some(o + &format!("cy_str_join_few((const CyS[]){{ {} }}, {}); }})", names.join(", "), v.len()))
    }
    /// `a + b + ...`: put together in one place. None: an ordinary sum of two texts
    pub fn text_sum(&mut self, e: &TE) -> Option<String> {
        let mut parts = vec![];
        self.text_parts(e, &mut parts);
        // "n" + str(x): x is written into the same text
        if let [front, n] = parts[..] {
            if let (TX::Str(l), Some((v, _))) = (&front.k, self.shown(n)) {
                if let Some(t) = self.front_num(l, v) {
                    return Some(t);
                }
            }
        }
        let new = |g: &Self, p: &TE| g.is_built(p);
        if new(self, parts[0]) || matches!(parts[0].k, TX::Str(_)) {
            return (parts.len() > 2 || parts.iter().any(|p| new(self, p))).then(|| self.built(&parts));
        }
        if parts.len() == 2 && !new(self, parts[1]) {
            return None;
        }
        // the first one may be a long text that grows in place: s = s + a + b in a loop must not copy it every time
        let (a, s) = (self.tmp(), self.tmp());
        let x = self.ex(parts[0]);
        let mut o = format!("({{ const CyS {a} = {x}; CySB {s}; cy_sb_init(&{s}); ");
        parts[1..].iter().for_each(|p| self.piece(&mut o, &format!("&{s}"), p));
        Some(o + &format!("cy_str_add({a}, &{s}, false); }})"))
    }

    /// Is this new text nothing that fits into registers anyway, like a character or a number?
    fn is_put_together(&self, e: &TE) -> bool {
        let number = |v: &TE| matches!(self.k(v.ty), TyK::Int(_));
        match &e.k {
            TX::Op("chr", _) => false,
            TX::FStr(p) => !matches!(&p[..], [FP::Val(v, _, None)] | [FP::Lit(_), FP::Val(v, _, None)] if number(v)),
            _ => self.is_built(e) && !self.shown(e).is_some_and(|(v, _)| number(v)),
        }
    }
    /// `s` with the texts `rest` behind it, in one step when some of them would become objects only to be copied; `s` will grow further.
    pub fn grown(&mut self, s: &TE, rest: &[&TE]) -> Option<String> {
        if !rest.iter().any(|e| self.is_put_together(e)) {
            return None;
        }
        let (a, b) = (self.tmp(), self.tmp());
        let x = self.ex(s);
        let mut o = format!("({{ const CyS {a} = {x}; CySB {b}; cy_sb_init(&{b}); ");
        rest.iter().for_each(|p| self.piece(&mut o, &format!("&{b}"), p));
        Some(o + &format!("cy_str_add({a}, &{b}, true); }})"))
    }

    // ---------------------------------------------------------------- join

    /// The variable and the statements of a list that is only filled, as in a comprehension
    fn join_parts<'a>(&self, list: &'a TE) -> Option<(LocalId, &'a [TS])> {
        let (TX::Block(b, r), false) = (&list.k, self.is_ready(list)) else { return None };
        let TX::Local(c) = r.k else { return None };
        let [TS { k: SX::Set(p, TE { k: TX::List(v), .. }), .. }, rest @ ..] = &b[..] else { return None };
        let l = &self.f.locals[c as usize];
        if !matches!(p.k, TX::Local(l) if l == c) || !v.is_empty() || l.store != Store::Plain || l.flag || self.f.gen {
            return None;
        }
        let (mut uses, mut fills) = (0, 0);
        deep(rest, &mut |e| uses += matches!(e.k, TX::Local(l) if l == c) as u32, &mut |s| fills += append_to(s, c).is_some() as u32);
        (uses == fills).then_some((c, rest))
    }
    fn join_piece(&mut self, o: &mut String, sb: &str, sep: &TE, list: &TE) {
        let (c, fill) = self.join_parts(list).expect("a list that is only filled");
        let more = self.tmp();
        o.push_str("{ ");
        let between = match &sep.k {
            TX::Str(s) if s.is_empty() => None,
            TX::Str(s) => Some(Sep::Text(s.clone())),
            _ => {
                let (x, s) = (self.ex(sep), self.tmp());
                write!(o, "const CyS {s} = {x}; ").unwrap();
                Some(Sep::Var(s))
            }
        };
        if between.is_some() {
            writeln!(o, "bool {more} = false;").unwrap();
        }
        self.f.joins.insert(c, Join { sb: sb.into(), more: between.map(|s| (more, s)) });
        // the buffer may grow in a round, and the text needs it after the round: no regions
        let (loops, regions) = (std::mem::take(&mut self.f.loops), std::mem::take(&mut self.regions));
        self.block(o, fill);
        (self.f.loops, self.regions) = (loops, regions);
        self.f.joins.remove(&c);
        o.push_str("} ");
    }
    /// `list.append(x)` of a list that is never made
    pub fn join_append(&mut self, o: &mut String, s: &TS) -> bool {
        let Some((c, x)) = any_append(s) else { return false };
        let Some(j) = self.f.joins.get(&c).cloned() else { return false };
        if let Some((more, sep)) = &j.more {
            match sep {
                Sep::Text(t) => write!(o, "if ({more}) {}{more} = true; ", self.literal(&j.sb, t)).unwrap(),
                Sep::Var(v) => write!(o, "if ({more}) cy_sb_str({}, {v}); {more} = true; ", j.sb).unwrap(),
            }
        }
        match &x.k {
            // this runs for every element: a short text needs no call. An element of a list was written long ago, so one load of both words does not wait.
            TX::Index(l, _) if matches!(self.c.t.k(l.ty), TyK::List(_)) && !self.is_ready(x) => {
                let x = self.ex(x);
                write!(o, "cy_sb_add({}, {x}); ", j.sb).unwrap();
            }
            _ => self.piece(o, &j.sb, x),
        }
        o.push('\n');
        true
    }
    /// The same list for some rounds of a loop that another thread does: they write into the buffer `sb`, and `more` tells whether there was an element. The C
    /// variable with the text between two elements, if there is one, is called like `sb` there, with `sep` in place of `&sb`.
    pub fn joined_apart(&self, l: LocalId, sb: &str, more: &str) -> (Join, Option<String>) {
        let j = &self.f.joins[&l];
        let mut var = None;
        let sep = j.more.as_ref().map(|(_, s)| match s {
            Sep::Text(t) => Sep::Text(t.clone()),
            Sep::Var(v) => {
                var = Some(v.clone());
                Sep::Var(sb.replace("&sb", "sep"))
            }
        });
        // without a separator nobody asks whether there was an element
        (Join { sb: sb.into(), more: Some((more.into(), sep.unwrap_or(Sep::Text(String::new())))) }, var)
    }
    /// Puts what such rounds have written behind the texts that are there; `any`: is there an element? `text`: the bytes and their number, as arguments
    pub fn join_rest(&self, o: &mut String, l: LocalId, any: &str, text: &str) {
        let j = &self.f.joins[&l];
        write!(o, "if ({any}) {{ ").unwrap();
        match &j.more {
            Some((more, Sep::Text(t))) => write!(o, "if ({more}) {}{more} = true; ", self.literal(&j.sb, t)).unwrap(),
            Some((more, Sep::Var(v))) => write!(o, "if ({more}) cy_sb_str({}, {v}); {more} = true; ", j.sb).unwrap(),
            None => {}
        }
        writeln!(o, "cy_sb_lit({}, {text}); }}", j.sb).unwrap();
    }
    /// Is this the variable of a list that is never made?
    pub fn is_joined(&self, l: LocalId) -> bool {
        self.f.joins.contains_key(&l)
    }
}

/// `list.append(x)` as a statement: the variable and x
fn any_append(s: &TS) -> Option<(LocalId, &TE)> {
    let SX::Expr(TE { k: TX::Op("list.append", v), .. }) = &s.k else { return None };
    let TX::Local(l) = v[0].k else { return None };
    Some((l, &v[1]))
}
fn append_to(s: &TS, c: LocalId) -> Option<&TE> {
    any_append(s).filter(|a| a.0 == c).map(|a| a.1)
}
