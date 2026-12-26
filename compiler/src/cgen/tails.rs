//! A function that counts something by calling itself, such as
//!     def check(n: Node) -> int:
//!         if n.left and n.right: return 1 + check(n.left) + check(n.right)
//!         return 1
//! is written as a loop for its last call: `acc_` holds what was added so far, and `n = n.right` is the next turn. The C compiler does that by itself only
//! for sums without overflow checks, and it puts such a function several levels deep into itself, which it cannot do with two calls.
//!
//! The numbers are added in another order, but nobody can tell: only functions that change nothing are written like this, and the loop gives up when one of
//! its sums leaves +-2^61. Then the function as it is written in the program (`fn5_all`) computes everything again: it has the right result, or raises the
//! right error at the right place. After TURNS turns the loop goes on in a new frame (`fn5_rest`). While all sums p[k] = t[0] + ... + t[k] and the result stay within +-2^61 (small numbers of the
//! program, up to 2^40 a turn, are added without a test: that is less than 2^54 more), every sum of the function as it is written is the result minus some
//! p[k] minus such a number, so none of them could have overflowed. Everything else in it (reading a field of None, an index) is computed in the old order.
//! That frame takes as much of the stack as TURNS short calls did, so endless recursion ends with the same error, and nearly as soon. The report of an error that nobody
//! catches names the function once instead of once for each turn, unless the program was built with --debug: then nothing is written like this.
use super::*;
use crate::ast::BinOp;

const TURNS: u32 = 10000;
/// Stack for so many turns, in bytes: 13 for each, less than calls take
const ROOM: u32 = 1 << 17;
/// Numbers of the program that are added without a test, all those of one turn: `return check(l) + check(r) + 1`
const SMALL: i128 = 1 << 40;

#[derive(Clone, Copy, Default, PartialEq)]
pub enum Sums {
    #[default]
    No,
    /// The loop; true: the next call of the function is not tested, because the test of `acc_` finds CY_UNKNOWN, too
    Loop(bool),
    /// The function as it is written, for the rare case
    All,
}
impl Sums {
    pub fn suffix(self) -> &'static str {
        match self {
            Sums::No => "",
            Sums::Loop(_) => "_sum",
            Sums::All => "_all",
        }
    }
}

/// `before + f(args) + after`
struct Last<'a> {
    before: Option<&'a TE>,
    args: &'a [TE],
    after: i128,
}

impl Gen<'_> {
    /// The body for the loop, when function `i` is one of those.
    pub fn adds_itself(&mut self, i: InstId) -> Option<(Vec<TS>, Sums)> {
        let x = &self.c.insts[i as usize];
        if off("tails") || self.opt.trace || x.is_gen || x.item.is_some() || self.c.t.sh(x.ret) != INT || self.self_by_ptr(i) || x.body.stmts.is_empty() {
            return None;
        }
        // quickly: most functions do not call themselves
        let (body, mut calls) = (x.body.clone(), vec![]);
        stmts::deep(&body.stmts, &mut |e| if let TX::Call(c, _) = &e.k { calls.push(*c) }, &mut |_| {});
        if calls.is_empty() || calls.iter().any(|c| self.canon(*c) != i) {
            return None;
        }
        if body.locals.iter().any(|l| l.store != Store::Plain || l.flag || self.owns(l.ty) || self.c.is_py(l.ty)) || (0..body.locals.len() as LocalId).any(|l| self.by_ref.contains(&(i, l)) || self.sites.own.contains_key(&(i, (false, l)))) {
            return None;
        }
        if !self.only_looks(&body.stmts) || !self.walks(i, &body) {
            return None;
        }
        let (mut b, mut other) = (body.stmts, false);
        (self.last_sums(i, &mut b, &mut other) && !other).then_some((b, Sums::Loop(false)))
    }

    /// Does every call of itself go on at a place that was read from memory, such as `n.left` or `pool[at].left`? Of functions that only compute, such as
    /// fib(n - 1) + fib(n - 2), the C compiler sees that calls of several levels are the same and computes them once. That is worth far more than a loop.
    fn walks(&mut self, i: InstId, body: &Body) -> bool {
        // variables that got their value from memory
        let mut from: HashSet<LocalId> = HashSet::new();
        stmts::deep(&body.stmts, &mut |_| {}, &mut |s| if let SX::Set(TE { k: TX::Local(l), .. }, v) = &s.k {
            let mut v = v;
            while let TX::Unwrap(a, _) | TX::Cast(a, _) | TX::Some(a) | TX::Num(a) = &v.k {
                v = a;
            }
            if matches!(v.k, TX::Field(..) | TX::VariantField(..) | TX::Index(..)) {
                from.insert(*l);
            }
        });
        let mut calls: Vec<*const TE> = vec![];
        stmts::deep(&body.stmts, &mut |e| if let TX::Call(..) = &e.k { calls.push(e) }, &mut |_| {});
        calls.into_iter().all(|e| {
            // SAFETY: the expressions are part of `body`, which nobody changes meanwhile
            let Some(args) = self.itself(i, unsafe { &*e }) else { return false };
            args.iter().zip(&body.params).any(|(a, p)| self.an_object(body.locals[*p as usize].ty) && comes_from(a, *p, &from, false))
        })
    }

    /// Is it an object that is there? With `if n is None: return 0` in front (or `if at < 0` for places in a list) the C compiler puts these short calls into
    /// the caller, half of all in a tree. As a loop such functions took up to twice as long, and so did others that walk through a list of nodes, or through small trees made of enums.
    fn an_object(&self, t: Ty) -> bool {
        self.is_ptr(t) && matches!(self.k(t), TyK::Adt(..)) && self.class_kind(t) == Some(ClassKind::Class)
    }

    fn a_number(&self, t: Ty) -> bool {
        matches!(self.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool)
    }

    /// Do these statements only read memory and set variables of the function? They may raise.
    fn only_looks(&self, b: &[TS]) -> bool {
        let (mut values, mut ok) = (true, true);
        stmts::deep(b, &mut |e| {
            values &=!self.c.is_py(e.ty) && match &e.k {
                TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::None | TX::Local(_) | TX::Global { .. } | TX::Some(_) | TX::Unwrap(..) | TX::IsNone(_) | TX::Cast(..) | TX::Not(_) | TX::And(..) | TX::Or(..)
                | TX::Truthy(_) | TX::Cond(..) | TX::Field(..) | TX::TupleGet(..) | TX::VariantIs(..) | TX::VariantField(..) | TX::Call(..) => true,
                TX::Num(a) | TX::Neg(a) | TX::Inv(a) => self.a_number(a.ty),
                TX::Bin(_, a, b) | TX::Cmp(_, a, b) => self.a_number(a.ty) && self.a_number(b.ty),
                TX::Index(a, i) => matches!(self.k(a.ty), TyK::List(_)) && matches!(self.k(i.ty), TyK::Int(_)),
                TX::Op("len", v) => v.iter().all(|a| matches!(self.k(a.ty), TyK::List(_) | TyK::Str)),
                TX::Op("abs" | "min2" | "max2", v) => v.iter().all(|a| self.a_number(a.ty)),
                _ => false,
            }
        }, &mut |s| {
            ok &= match &s.k {
                SX::Set(p, _) => matches!(p.k, TX::Local(_)),
                SX::Aug(p, _, v) => matches!(p.k, TX::Local(_)) && self.a_number(p.ty) && self.a_number(v.ty),
                SX::If(..) | SX::Arms(_) | SX::Block(_) | SX::Return(Some(_)) => true,
                _ => false,
            }
        });
        values && ok
    }

    /// `return x if c else y` becomes two statements. Is there a sum with a last call? `other`: one that adds more than small numbers and one call in front of it.
    /// Such a function stays as it is: `s = t.v ^ p; if t.l: s += f(t.l); if t.r: s += f(t.r); return s` took half as long again as a loop.
    fn last_sums(&mut self, i: InstId, b: &mut [TS], other: &mut bool) -> bool {
        let mut found = false;
        for s in b {
            let sp = s.sp;
            if let SX::Return(Some(e)) = &mut s.k {
                let int = self.c.t.sh(e.ty) == INT;
                if let TX::Cond(_, x, y) = &e.k {
                    if int && self.c.t.sh(x.ty) == INT && self.c.t.sh(y.ty) == INT {
                        let TX::Cond(c, x, y) = std::mem::replace(&mut e.k, TX::None) else { unreachable!() };
                        let ret = |x: TE| vec![TS { sp, k: SX::Return(Some(x)) }];
                        s.k = SX::If(*c, ret(*x), ret(*y));
                    }
                }
            }
            match &mut s.k {
                SX::Return(Some(e)) => {
                    if let Some(l) = self.last_sum(i, e) {
                        found |= l.before.is_some() || l.after != 0;
                        *other |= l.before.is_some_and(|e| !self.small_sum(i, e, &mut 0, &mut 0));
                    }
                }
                SX::If(_, x, y) => {
                    found |= self.last_sums(i, x, other);
                    found |= self.last_sums(i, y, other);
                }
                SX::Block(x) => found |= self.last_sums(i, x, other),
                SX::Arms(v) => v.iter_mut().for_each(|a| found |= self.last_sums(i, &mut a.body, other)),
                _ => {}
            }
        }
        found
    }

    /// The arguments, when `e` is a call of function `i`.
    fn itself<'a>(&mut self, i: InstId, e: &'a TE) -> Option<&'a [TE]> {
        match &e.k {
            TX::Call(c, v) if self.c.t.sh(e.ty) == INT && self.canon(*c) == i => Some(v),
            _ => None,
        }
    }

    fn last_sum<'a>(&mut self, i: InstId, mut e: &'a TE) -> Option<Last<'a>> {
        let mut after = 0;
        loop {
            if let Some(args) = self.itself(i, e) {
                return Some(Last { before: None, args, after });
            }
            let TX::Bin(BinOp::Add, a, b) = &e.k else { return None };
            if [e.ty, a.ty, b.ty].iter().any(|t| self.c.t.sh(*t) != INT) {
                return None;
            }
            if let TX::Int(n) = b.k {
                after += n;
                if n.abs() > SMALL || after.abs() > SMALL {
                    return None;
                }
                e = a;
                continue;
            }
            return self.itself(i, b).map(|args| Last { before: Some(a), args, after });
        }
    }

    /// Is this one call of the function with small numbers added, none of them negative? CY_UNKNOWN is -2^63, so with such a number and `acc_` it is still far
    /// outside of +-2^61, also when that sum starts again from the other end.
    fn small_sum(&mut self, i: InstId, e: &TE, calls: &mut u32, sum: &mut i128) -> bool {
        match &e.k {
            TX::Int(n) => { *sum += n; *n >= 0 && *sum <= SMALL }
            TX::Bin(BinOp::Add, a, b) => self.small_sum(i, a, calls, sum) && self.small_sum(i, b, calls, sum),
            _ => { *calls += 1; *calls == 1 && self.itself(i, e).is_some() }
        }
    }

    /// Text of a call of the function that is written, inside of its two versions
    pub fn call_itself(&mut self, i: InstId, v: &[TE]) -> Option<String> {
        if self.f.sums == Sums::No || self.canon(i) != self.f.inst {
            return None;
        }
        let (f, sums) = (format!("fn{}{}", self.f.inst, self.f.sums.suffix()), self.f.sums);
        if sums == Sums::Loop(true) {
            self.f.sums = Sums::Loop(false); // the calls in the arguments are tested
        }
        let c = self.seq_all(v, |_, x| format!("{f}({})", x.join(", ")));
        if sums != Sums::Loop(false) {
            return Some(c);
        }
        let t = self.tmp();
        Some(format!("({{ i64 {t} = {c}; if (CY_UNLIKELY({t} == CY_UNKNOWN)) return CY_UNKNOWN; {t}; }})"))
    }

    /// `return v` in the loop
    pub fn ret_sum(&mut self, o: &mut String, v: &TE) {
        let i = self.f.inst;
        if let (TX::Int(n), true) = (&v.k, self.c.t.sh(v.ty) == INT) {
            if n.abs() <= SMALL {
                writeln!(o, "return acc_ + {n}LL;").unwrap();
                return;
            }
        }
        let last = self.last_sum(i, v);
        o.push_str("{ ");
        if let Some(e) = last.as_ref().map_or(Some(v), |l| l.before) {
            let mut calls = 0;
            let small = self.small_sum(i, e, &mut calls, &mut 0) && calls == 1;
            self.f.sums = Sums::Loop(small);
            let (x, t) = (self.ex(e), self.tmp());
            self.f.sums = Sums::Loop(false);
            if small {
                write!(o, "i64 {t} = {x}; acc_ = (i64)((u64)acc_ + (u64){t}); if (CY_WIDE(acc_)) return CY_UNKNOWN; ").unwrap();
            } else {
                write!(o, "i64 {t} = {x}; if (CY_UNLIKELY(__builtin_add_overflow(acc_, {t}, &acc_)) || CY_WIDE(acc_)) return CY_UNKNOWN; ").unwrap();
            }
        }
        let Some(l) = last else {
            o.push_str("return acc_; }\n");
            return;
        };
        if l.after != 0 {
            write!(o, "acc_ += {}LL; ", l.after).unwrap();
        }
        let params = self.c.insts[i as usize].body.params.clone();
        let mut set = String::new();
        for (p, a) in params.iter().zip(l.args) {
            let (x, t, ct) = (self.ex(a), self.tmp(), self.cty(self.f.locals[*p as usize].ty));
            write!(o, "{ct} {t} = {x}; ").unwrap();
            write!(set, "p{p} = {t}; ").unwrap();
        }
        let args = params.iter().map(|p| format!("p{p}")).collect::<Vec<_>>().join(", ");
        writeln!(o, "{set}if (CY_UNLIKELY(!--turns_)) {{ i64 r_ = fn{i}_rest({args}); return __builtin_add_overflow(acc_, r_, &acc_) || CY_WIDE(acc_) ? CY_UNKNOWN : acc_; }} goto again_; }}").unwrap();
    }

    /// What stands at the beginning of the loop, and the function that the others call
    pub fn sum_head(&self) -> String {
        format!("  i64 acc_ = 0; u32 turns_ = {TURNS};\nagain_:;\n")
    }
    pub fn sum_door(&mut self, i: InstId) {
        let sig = self.signature(i, &format!("fn{i}"));
        let rest = self.signature(i, &format!("fn{i}_rest"));
        let rest = format!("static __attribute__((noinline)) CY_COLD {}", rest.strip_prefix("inline ").unwrap_or(&rest));
        writeln!(self.protos, "{rest};").unwrap();
        let args = self.c.insts[i as usize].body.params.iter().map(|p| format!("p{p}")).collect::<Vec<_>>().join(", ");
        // every page is touched, the last one first, so that the end of the stack is noticed
        writeln!(self.funcs, "{rest} {{\n  volatile char room_[{ROOM}];\n  for (i64 k_ = {ROOM} - 1; k_ > 0; k_ -= 4096) room_[k_] = 0;\n  i64 r_ = fn{i}_sum({args});\n  room_[0] = 0;\n  return r_;\n}}").unwrap();
        writeln!(self.funcs, "static {sig} {{ // {}\n  i64 r_ = fn{i}_sum({args});\n  return CY_UNLIKELY(r_ == CY_UNKNOWN) ? fn{i}_all({args}) : r_;\n}}", self.c.insts[i as usize].name.replace('\n', " ")).unwrap();
    }
}

/// Is this a variable of `from`, or something in it, or something that the object or the place in parameter `p` leads to? `read`: a field or an element was taken
fn comes_from(e: &TE, p: LocalId, from: &HashSet<LocalId>, read: bool) -> bool {
    match &e.k {
        TX::Unwrap(a, _) | TX::Cast(a, _) | TX::Some(a) | TX::Num(a) | TX::TupleGet(a, _) => comes_from(a, p, from, read),
        TX::Field(a, ..) | TX::VariantField(a, ..) => comes_from(a, p, from, true),
        TX::Index(a, i) => comes_from(a, p, from, true) || comes_from(i, p, from, true),
        TX::Local(l) => from.contains(l) || read && *l == p,
        _ => false,
    }
}
