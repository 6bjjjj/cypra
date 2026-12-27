//! `**kwargs` that a function changes before it passes them on: `kwargs.setdefault("width", 80)`, `kwargs.pop("verbose", False)`, `kwargs["x"] = 1`. The call
//! `f(**kwargs)` needs the names while compiling, so this file follows through the body which ones the dict has at each call. A name that it may have or
//! not makes two calls, and the running program chooses. What nobody changes stays the plain parameter that it is (spread.rs).
use super::spread::walk_mut;
use super::*;

#[derive(Clone, Copy, PartialEq)]
enum Has { Yes, No, Maybe }

/// What a statement does to the dict; the flag beside it: it surely does so
enum Deed {
    Add(String),
    Drop(String),
    /// Some names may go.
    Less,
    Clear,
    /// Names may come that are not written here.
    More,
}

#[derive(Clone, Default)]
struct Keys {
    names: Vec<(String, Has)>,
    open: bool,
}
impl Keys {
    fn get(&self, n: &str) -> Has {
        self.names.iter().find(|x| x.0 == n).map_or(Has::No, |x| x.1)
    }
    fn set(&mut self, n: &str, h: Has) {
        match self.names.iter_mut().find(|x| x.0 == n) {
            Some(x) => x.1 = h,
            None => self.names.push((n.to_string(), h)),
        }
    }
    fn apply(&mut self, d: &Deed, sure: bool) {
        match d {
            Deed::Add(n) => if sure { self.set(n, Has::Yes) } else if self.get(n) == Has::No { self.set(n, Has::Maybe) },
            Deed::Drop(n) => if sure { self.set(n, Has::No) } else if self.get(n) == Has::Yes { self.set(n, Has::Maybe) },
            Deed::Less => self.names.iter_mut().filter(|x| x.1 == Has::Yes).for_each(|x| x.1 = Has::Maybe),
            Deed::Clear if sure => *self = Keys::default(),
            Deed::Clear => self.apply(&Deed::Less, false),
            Deed::More => self.open = true,
        }
    }
    fn merge(mut self, o: Keys) -> Keys {
        for n in self.names.iter().chain(&o.names).map(|x| x.0.clone()).collect::<Vec<_>>() {
            if self.get(&n) != o.get(&n) {
                self.set(&n, Has::Maybe);
            }
        }
        self.open |= o.open;
        self
    }
}

struct Follow<'a> {
    kw: &'a str,
    /// The names of this call, each of them also a parameter of its own
    names: &'a [String],
    /// Names that get another value somewhere, or all of them
    dirty: HashSet<String>,
    all_dirty: bool,
    deeds: u32,
}

/// Rewrites the calls `f(**kw)` in `b`. Without any change of the dict: false, and nothing has happened.
pub fn follow(b: &mut [Stmt], kw: &str, names: &[String]) -> bool {
    let mut f = Follow { kw, names, dirty: HashSet::new(), all_dirty: false, deeds: 0 };
    let start = Keys { names: names.iter().map(|n| (n.clone(), Has::Yes)).collect(), open: false };
    let all = f.loose(b, start.clone());
    if f.deeds == 0 {
        return false;
    }
    f.block(b, start, &all);
    true
}

fn text(e: &Expr) -> Option<&String> {
    if let EK::Str(s) = &e.kind { Some(s) } else { None }
}

impl Follow<'_> {
    fn me(&self, e: &Expr) -> bool {
        matches!(&e.kind, EK::Name(n) if n == self.kw)
    }
    fn written(&mut self, n: Option<&String>, sure: bool, out: &mut Vec<(Deed, bool)>) {
        self.deeds += 1;
        match n {
            Some(n) => {
                self.dirty.insert(n.clone());
                out.push((Deed::Add(n.clone()), sure));
            }
            None => {
                self.all_dirty = true;
                out.push((Deed::More, sure));
            }
        }
    }
    /// The names of `{"a": 1, **kw}`
    fn display(&mut self, e: &Expr, sure: bool, out: &mut Vec<(Deed, bool)>) {
        match &e.kind {
            EK::Dict(v) => {
                for (k, _) in v {
                    if !matches!(&k.kind, EK::Star(x) if self.me(x)) {
                        self.written(text(k), sure, out);
                    }
                }
            }
            _ => self.written(None, sure, out),
        }
    }
    fn expr(&mut self, e: &Expr, sure: bool, out: &mut Vec<(Deed, bool)>) {
        match &e.kind {
            EK::Cond(c, a, b) => {
                self.expr(c, sure, out);
                self.expr(a, false, out);
                return self.expr(b, false, out);
            }
            EK::And(a, b) | EK::Or(a, b) => {
                self.expr(a, sure, out);
                return self.expr(b, false, out);
            }
            EK::Lambda(_) => return,
            _ => {}
        }
        let sure = sure && !matches!(e.kind, EK::Comp { .. });
        syntax::each_expr(e, &mut |x| self.expr(x, sure, out));
        let EK::Call(f, args) = &e.kind else { return };
        let EK::Attr(o, m) = &f.kind else { return };
        if !self.me(o) {
            return;
        }
        let first = args.first().filter(|a| a.name.is_none() && !a.star).and_then(|a| text(&a.value));
        match m.as_str() {
            "setdefault" => self.written(first, sure, out),
            "update" => {
                for a in args {
                    match &a.name {
                        Some(n) if n != "**" => self.written(Some(n), sure, out),
                        Some(_) => self.written(None, sure, out),
                        None => self.display(&a.value, sure, out),
                    }
                }
            }
            "pop" | "popitem" | "clear" => {
                self.deeds += 1;
                out.push((match first {
                    Some(n) if m == "pop" => Deed::Drop(n.clone()),
                    _ if m == "clear" => Deed::Clear,
                    _ => Deed::Less,
                }, sure));
            }
            _ => {}
        }
    }
    /// What the expressions of one statement do, without the blocks in it
    fn stmt(&mut self, s: &Stmt, sure: bool) -> Vec<(Deed, bool)> {
        let mut out = vec![];
        syntax::each_part(s, &mut |e| self.expr(e, sure, &mut out), &mut |_| {});
        let (targets, value): (Vec<&Expr>, Option<&Expr>) = match &s.kind {
            SK::Assign(t, v) => (t.iter().collect(), Some(v)),
            SK::AnnAssign(t, _, v) => (vec![t], v.as_ref()),
            SK::AugAssign(t, _, v) => {
                match &t.kind {
                    EK::Index(b, k) if self.me(b) => self.written(text(k), sure, &mut out),
                    EK::Name(_) if self.me(t) => self.display(v, sure, &mut out),
                    _ => {}
                }
                return out;
            }
            SK::Del(v) => {
                for t in v {
                    if let EK::Index(b, k) = &t.kind {
                        if self.me(b) {
                            self.deeds += 1;
                            out.push((text(k).map_or(Deed::Less, |k| Deed::Drop(k.clone())), sure));
                        }
                    }
                }
                return out;
            }
            _ => return out,
        };
        for t in targets {
            match &t.kind {
                EK::Index(b, k) if self.me(b) => self.written(text(k), sure, &mut out),
                EK::Name(_) if self.me(t) => {
                    // kw = {**kw, "a": 1}, kw = dict(kw, a=1), or another dict
                    self.deeds += 1;
                    let keeps = |c: &Self, e: &Expr| matches!(&e.kind, EK::Dict(v) if v.iter().any(|x| matches!(&x.0.kind, EK::Star(x) if c.me(x))));
                    match value {
                        Some(v) if keeps(self, v) => self.display(v, sure, &mut out),
                        Some(Expr { kind: EK::Call(f, a), .. }) if matches!(&f.kind, EK::Name(n) if n == "dict") && a.first().is_some_and(|a| a.name.is_none() && !a.star && self.me(&a.value)) => {
                            a[1..].iter().for_each(|a| self.written(a.name.as_ref().filter(|n| *n != "**"), sure, &mut out));
                        }
                        Some(v) => {
                            out.push((Deed::Clear, sure));
                            self.all_dirty = true;
                            self.display(v, sure, &mut out);
                        }
                        None => {}
                    }
                }
                _ => {}
            }
        }
        out
    }
    /// What `"a" in kw` says about the names in the branch for true or for false; false: that branch never runs
    fn learn(&self, c: &Expr, yes: bool, k: &mut Keys) -> bool {
        match &c.kind {
            EK::Paren(x) => self.learn(x, yes, k),
            EK::Not(x) => self.learn(x, !yes, k),
            EK::And(a, b) if yes => self.learn(a, yes, k) & self.learn(b, yes, k),
            EK::Or(a, b) if !yes => self.learn(a, yes, k) & self.learn(b, yes, k),
            EK::Cmp(a, v) => {
                let (Some(n), [(op @ (CmpOp::In | CmpOp::NotIn), b)]) = (text(a), &v[..]) else { return true };
                if !self.me(b) || k.open {
                    return true;
                }
                let now = if (*op == CmpOp::In) == yes { Has::Yes } else { Has::No };
                match k.get(n) {
                    Has::Maybe => k.set(n, now),
                    was => return was == now,
                }
                true
            }
            _ => true,
        }
    }
    /// The state in which anything in `b` may have happened or not
    fn loose(&mut self, b: &[Stmt], mut k: Keys) -> Keys {
        for s in b {
            self.stmt(s, false).iter().for_each(|d| k.apply(&d.0, false));
            let mut subs: Vec<&[Stmt]> = vec![];
            syntax::each_part(s, &mut |_| {}, &mut |b| subs.push(b));
            for b in subs {
                k = self.loose(b, k);
            }
        }
        k
    }
    fn block(&mut self, b: &mut [Stmt], mut k: Keys, all: &Keys) -> Keys {
        for s in b {
            let deeds = self.stmt(s, true);
            let span = s.span;
            let one = |c: &Self, e: &mut Expr, k: &Keys| {
                let mut s = Stmt { kind: SK::Expr(std::mem::replace(e, mk_expr(EK::None, span))), span };
                c.calls(&mut s, k);
                if let SK::Expr(x) = s.kind {
                    *e = x;
                }
            };
            let done = |mut k: Keys| {
                deeds.iter().for_each(|d| k.apply(&d.0, d.1));
                k
            };
            k = match &mut s.kind {
                SK::If(c, x, y) => {
                    one(self, c, &k);
                    k = done(k);
                    let leaves = |b: &[Stmt]| b.last().is_some_and(|s| matches!(s.kind, SK::Return(_) | SK::Raise(_) | SK::Break | SK::Continue));
                    let (mut p, mut q) = (k.clone(), k);
                    let (then, other) = (self.learn(c, true, &mut p), self.learn(c, false, &mut q));
                    let (p, q) = (self.block(x, p, all), self.block(y, q, all));
                    if leaves(x) || !then { q } else if leaves(y) || !other { p } else { p.merge(q) }
                }
                SK::While(c, x, y) => {
                    let k = self.loose(x, done(k));
                    one(self, c, &k);
                    self.block(x, k.clone(), all);
                    self.block(y, k, all)
                }
                SK::For { iter, body, orelse, .. } => {
                    one(self, iter, &k);
                    let k = self.loose(body, done(k));
                    self.block(body, k.clone(), all);
                    self.block(orelse, k, all)
                }
                SK::With(items, x) => {
                    items.iter_mut().for_each(|i| one(self, &mut i.0, &k));
                    self.block(x, done(k), all)
                }
                SK::Try { body, handlers, orelse, finally } => {
                    let broken = self.loose(body, k.clone());
                    let mut r = self.block(body, k, all);
                    r = self.block(orelse, r, all);
                    for h in handlers {
                        r = self.block(&mut h.body, broken.clone(), all).merge(r);
                    }
                    let end = if finally.is_empty() { r } else { r.merge(broken) };
                    self.block(finally, end, all)
                }
                SK::Match(e, cases) => {
                    one(self, e, &k);
                    k = done(k);
                    let mut r = k.clone();
                    for c in cases {
                        r = self.block(&mut c.body, k.clone(), all).merge(r);
                    }
                    r
                }
                SK::Def(_) => {
                    self.calls(s, all); // it runs at any time
                    k
                }
                _ => {
                    self.calls(s, &k);
                    done(k)
                }
            };
        }
        k
    }
    fn calls(&self, s: &mut Stmt, k: &Keys) {
        walk_mut(s, self.kw, &mut |e| {
            let EK::Call(f, args) = &e.kind else { return };
            let Some(at) = args.iter().position(|a| a.name.as_deref() == Some("**") && self.me(&a.value)) else { return };
            let sp = e.span;
            let me = || name_expr(self.kw, sp);
            let key = |n: &str| Box::new(mk_expr(EK::Str(n.into()), sp));
            let call = |f: &str, a: Vec<Expr>| mk_expr(EK::Call(Box::new(name_expr(f, sp)), a.into_iter().map(|value| Arg { name: None, star: false, value }).collect()), sp);
            let arg = |n: &String| {
                let same = !self.all_dirty && !self.dirty.contains(n) && self.names.contains(n);
                Arg { name: Some(n.clone()), star: false, value: if same { name_expr(&format!("{}${n}", self.kw), sp) } else { mk_expr(EK::Index(Box::new(me()), key(n)), sp) } }
            };
            let of = |h: Has| k.names.iter().filter(|x| x.1 == h).map(|x| x.0.clone()).collect::<Vec<_>>();
            let (yes, maybe) = (of(Has::Yes), of(Has::Maybe));
            if maybe.len() > 4 {
                *e = call("__error", vec![*key(&format!("which names '**{}' has is known only when the program runs: name the arguments", self.kw))]);
                return;
            }
            // every choice of the uncertain names is a call of its own
            let mut all: Vec<Expr> = (0..1usize << maybe.len()).map(|bits| {
                let mut a = args.clone();
                let some = maybe.iter().enumerate().filter(|(i, _)| bits >> i & 1 == 1).map(|x| x.1);
                a.splice(at..at + 1, yes.iter().chain(some).map(arg));
                mk_expr(EK::Call(f.clone(), a), sp)
            }).collect();
            for n in maybe.iter().rev() {
                let test = mk_expr(EK::Cmp(key(n), vec![(CmpOp::In, me())]), sp);
                let with = all.split_off(all.len() / 2);
                all = with.into_iter().zip(all).map(|(x, y)| mk_expr(EK::Cond(Box::new(test.clone()), Box::new(x), Box::new(y)), sp)).collect();
            }
            let mut r = all.pop().unwrap();
            if k.open {
                let known = k.names.iter().filter(|x| x.1 != Has::No).map(|x| x.0.as_str()).collect::<Vec<_>>().join(",");
                let name = crate::sugar::dotted(f).unwrap_or_default();
                r = mk_expr(EK::Cond(Box::new(call("!_only_names", vec![me(), *key(&known), *key(name.rsplit('.').next().unwrap())])), Box::new(r.clone()), Box::new(r)), sp);
            }
            *e = r;
        });
    }
}
