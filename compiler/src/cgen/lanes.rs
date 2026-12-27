//! Numbers of a fixed size, conversions and rounding in the loops of blocks.rs, in forms that the C compiler can turn into vectors. A check that
//! jumps out of the loop would end that. So a failure is only noted, in one variable for numbers of 32 bits (`e`) and one for those of 64 bits
//! (`g`), because a vector of small numbers should not have to be widened for it. Any bit in them means: the block does not count.
//!
//! Nothing here may be undefined in C, not even in a block that does not count: sums wrap around, and a float is put into the range of i32 before
//! it is converted.
use super::*;
use crate::ast::BinOp;

/// The C type in which numbers of this kind can wrap around
fn wrapping(k: IntK) -> &'static str {
    if k.bits() == 64 { "u64" } else { "u32" }
}

impl Gen<'_> {
    /// The variable that notes failures of numbers in 32 or 64 bits. (Not `g` and a number: these are the variables of modules.)
    fn failures(&self, k: IntK) -> String {
        format!("{}{}", if k.bits() == 64 { "ng" } else { "e" }, self.f.loose.as_ref().expect("a block").id)
    }

    /// `v` of kind `a` as a `b`, which does not have all of its values
    pub fn loose_conv(&mut self, v: &str, a: IntK, b: IntK) -> String {
        let (t, w, m) = (self.tmp(), wrapping(a), self.failures(a));
        let x = format!("({w}){t}");
        let bad = match (a.signed(), b.signed()) {
            // only the negative ones do not fit
            (true, false) if b.bits() >= a.bits() => format!("{x} >> {}", if a.bits() == 64 { 63 } else { 31 }),
            (false, true) => format!("{x} >> {}", b.bits() - 1),
            (true, true) => format!("({x} + ({w}){}ull) >> {}", 1u64 << (b.bits() - 1), b.bits()),
            _ => format!("{x} >> {}", b.bits()),
        };
        format!("({{ const {} {t} = {v}; {m} |= {bad}; ({}){t}; }})", a.c_name(), b.c_name())
    }

    /// `int(x)` and the like for a float, also several in a row: `u8(int(x))`. Only results that an i32 holds count: processors convert these in
    /// vectors. A float that is too large, or NaN, becomes 0 before it is converted. `j`: a variable whose sign notes failures
    pub fn loose_round(&mut self, e: &TE) -> Option<String> {
        if !matches!(self.k(e.ty), TyK::Int(_)) {
            return None;
        }
        // the range of all these kinds together
        let (mut x, (mut lo, mut hi)) = (e, (-(1i128 << 31), (1i128 << 31) - 1));
        while let (TX::Num(y), TyK::Int(k)) = (&x.k, self.k(x.ty)) {
            (lo, hi) = (lo.max(k.range().0), hi.min(k.range().1));
            x = y;
        }
        let (ct, w, abs, bytes) = match self.k(x.ty) {
            TyK::F32 => ("f32", "u32", "__builtin_fabsf", 4),
            TyK::F64 => ("f64", "u64", "__builtin_fabs", 8),
            _ => return None,
        };
        let v = self.ex(x);
        let (t, b, m, z, r, to) = (self.tmp(), self.tmp(), self.tmp(), self.tmp(), self.tmp(), self.cty(e.ty));
        let note = self.failures(if bytes == 4 { IntK::I32 } else { IntK::I64 });
        // i8 and i16 are tested as whole numbers
        let small = [IntK::I8, IntK::I16].into_iter().find(|k| k.range() == (lo, hi));
        let limit = if small.is_some() || lo < 0 { 1u64 << 31 } else { hi as u64 + 1 };
        let negative = if lo < 0 { String::new() } else { format!("j{} |= (u32){r}; ", self.f.loose.as_ref().unwrap().id) };
        let number = format!("({{ const {ct} {t} = {v}; {ct} {z}; {w} {b}; const {w} {m} = -({w})({abs}({t}) < {limit}.0{}); memcpy(&{b}, &{t}, {bytes}); {b} &= {m}; memcpy(&{z}, &{b}, {bytes}); const i32 {r} = (i32){z}; {note} |= ~{m}; {negative}{r}; }})", if bytes == 4 { "f" } else { "" });
        Some(match small {
            Some(k) => format!("(({to}){})", self.loose_conv(&number, IntK::I32, k)),
            None => format!("(({to}){number})"),
        })
    }

    /// The integer `v`, the value of `e`, as a float. blocks.rs has made sure that an i64 stays below 2**51.
    pub fn loose_float(&mut self, v: &str, k: IntK, to: Ty, e: &TE) -> String {
        let ct = self.cty(to);
        match k {
            _ if k.bits() == 64 && (self.is_narrow() || self.fits_i32(e)) || k == IntK::U32 && self.bits(e) <= 31 => format!("(({ct})(i32){v})"),
            IntK::I64 | IntK::U32 => format!("(({ct})bg_vf64((i64){v}))"),
            _ => format!("(({ct}){v})"),
        }
    }

    /// `min(int(a) + int(b), 255)` and `max(int(a) - int(b), 0)` for two u8, and the same for u16: the two numbers
    pub fn stays_at_end<'a>(&self, n: &str, v: &'a [TE]) -> Option<(&'a TE, &'a TE, IntK)> {
        let [TE { k: TX::Bin(op, a, b), .. }, end] = v else { return None };
        let (TX::Num(a), TX::Num(b), TyK::Int(k)) = (&a.k, &b.k, self.k(match &a.k { TX::Num(x) => x.ty, _ => return None })) else { return None };
        let last = if n == "min2" { k.range().1 } else { 0 };
        let fits = matches!((n, op), ("min2", BinOp::Add) | ("max2", BinOp::Sub));
        (fits && matches!(k, IntK::U8 | IntK::U16) && self.k(b.ty) == TyK::Int(k) && self.k(v[0].ty) == TyK::Int(IntK::I64) && exprs::const_val(end) == Some(last)).then_some((a, b, k))
    }

    /// `a op b` for kinds other than i64; `fits`: the result is known to fit.
    pub fn loose_sized(&mut self, op: BinOp, k: IntK, a: &str, b: &str, fits: bool) -> Option<String> {
        use BinOp::*;
        let (ct, w, bits) = (k.c_name(), wrapping(k), k.bits());
        let o = match op {
            Add | WAdd => "+",
            Sub | WSub => "-",
            Mul | WMul => "*",
            Shl => return Some(format!("(({ct})(({w}){a} << {b}))")),
            _ => return None,
        };
        if fits || matches!(op, WAdd | WSub | WMul) {
            return Some(format!("(({ct})(({w}){a} {o} ({w}){b}))"));
        }
        Some(match (op, bits) {
            // exact in 32 bits
            (Mul, 16) if !k.signed() => self.loose_conv(&format!("((u32){a} * (u32){b})"), IntK::U32, k),
            (_, 8 | 16) => self.loose_conv(&format!("((i32){a} {o} (i32){b})"), IntK::I32, k),
            (Mul, 32) => {
                let (p, m) = (self.tmp(), self.failures(IntK::I64));
                if k.signed() {
                    format!("({{ const i64 {p} = (i64){a} * (i64){b}; {m} |= ((u64){p} + 2147483648ull) >> 32; (i32){p}; }})")
                } else {
                    format!("({{ const u64 {p} = (u64){a} * (u64){b}; {m} |= {p} >> 32; (u32){p}; }})")
                }
            }
            (Mul, _) => return None,
            _ => {
                let (x, y, r, m) = (self.tmp(), self.tmp(), self.tmp(), self.failures(k));
                // the carry, the borrow, or the wrong sign, in the upper bit
                let bad = match (op, k.signed()) {
                    (Add, false) => format!("({x} & {y}) | (({x} | {y}) & ~{r})"),
                    (_, false) => format!("(~{x} & {y}) | ((~{x} | {y}) & {r})"),
                    (Add, true) => format!("({x} ^ {r}) & ({y} ^ {r})"),
                    (_, true) => format!("({x} ^ {y}) & ({x} ^ {r})"),
                };
                format!("({{ const {w} {x} = ({w}){a}, {y} = ({w}){b}, {r} = {x} {o} {y}; {m} |= ({bad}) >> {}; ({ct}){r}; }})", bits - 1)
            }
        })
    }

    /// The old value of an element that `op=` changes, for i64: its magnitude matters.
    pub fn loose_old(&mut self, x: &str) -> String {
        let t = self.tmp();
        let l = self.f.loose.as_ref().expect("a block");
        format!("({{ const i64 {t} = {x}; {} |= (u64){t} + {}ULL; {t}; }})", l.seen, 1u64 << (l.most - 1))
    }

    /// By how much an index grows from round to round, when that is the same for all rounds and follows from the counters alone, whatever else the
    /// loop computes.
    pub fn slope(&self, i: &TE, m: &Moves) -> Option<i64> {
        self.slope_(i, m, 4)
    }
    /// `deep`: so many variables may stand for each other's values, which can go in a circle: `a, b = b, a`
    fn slope_(&self, i: &TE, m: &Moves, deep: u32) -> Option<i64> {
        let int = self.k(i.ty) == TyK::Int(IntK::I64);
        // no variable in it that the loop changes
        let still = |e: &TE| {
            let mut moves = false;
            stmts::each_expr(e, &mut |x| if let TX::Local(l) = x.k { moves |= (m.vars)(l).is_some() || self.f.loop_sets.contains(&l) });
            !moves
        };
        match &i.k {
            TX::Int(_) => Some(0),
            TX::Local(l) => match ((m.vars)(*l), m.defs.get(l)) {
                (Some(k), _) => k,
                (_, Some(d)) => if deep > 0 { self.slope_(d, m, deep - 1) } else { None },
                _ => (!self.f.loop_sets.contains(l)).then_some(0),
            },
            TX::Bin(BinOp::Add, a, b) if int => self.slope_(a, m, deep)?.checked_add(self.slope_(b, m, deep)?),
            TX::Bin(BinOp::Sub, a, b) if int => self.slope_(a, m, deep)?.checked_sub(self.slope_(b, m, deep)?),
            TX::Bin(BinOp::Mul, a, b) if int => {
                let times = |x: &TE| exprs::const_val(x).and_then(|v| i64::try_from(v).ok()).filter(|v| v.abs() <= 1 << 20);
                match (self.slope_(a, m, deep)?, self.slope_(b, m, deep)?, times(a), times(b)) {
                    (0, 0, ..) => Some(0),
                    (x, _, _, Some(k)) => x.checked_mul(k),
                    (_, y, Some(k), _) => y.checked_mul(k),
                    _ => None,
                }
            }
            TX::Num(x) if matches!((self.k(x.ty), int), (TyK::Int(k), true) if k.fits_in(IntK::I64)) => self.slope_(x, m, deep).filter(|k| *k == 0 || self.k(x.ty) == TyK::Int(IntK::I64)),
            // the loop changes no fields
            TX::Field(b, ..) if int && !self.is_struct(b.ty) && self.harmless(i) => still(i).then_some(0),
            // always the same element of a list that the loop does not change
            TX::Index(l, j) if matches!(self.k(l.ty), TyK::List(_)) && matches!(self.k(i.ty), TyK::Int(_)) => {
                let sure = m.early || self.placed(i);
                (sure && self.harmless(l) && still(l) && self.slope_(j, m, deep) == Some(0) && !m.stored.iter().any(|s| self.may_be_same(s, l))).then_some(0)
            }
            _ => None,
        }
    }

    /// Between which numbers this index lies whatever happens, also in a block that turns out not to count. That follows from its form alone:
    /// `x & 63`, the element of a list of bytes, `a[i] >> 4`.
    pub fn spread(&self, i: &TE, m: &Moves, deep: u32) -> (i128, i128) {
        let TyK::Int(k) = self.k(i.ty) else { return (0, 1) }; // a bool
        let all = k.range();
        let of = |x: &TE| self.spread(x, m, deep);
        // a value that does not fit wraps around: then it may be anything
        let fits = |lo: i128, hi: i128| if lo >= all.0 && hi <= all.1 { (lo, hi) } else { all };
        match &i.k {
            TX::Int(v) => (*v, *v),
            TX::Local(l) => match m.defs.get(l) {
                Some(d) if deep > 0 => self.spread(d, m, deep - 1),
                _ => all,
            },
            TX::Num(x) if matches!(self.k(x.ty), TyK::Int(_) | TyK::Bool) => {
                let (lo, hi) = of(x);
                fits(lo, hi)
            }
            TX::Bin(op, a, b) => {
                let (x, y, c) = (of(a), of(b), exprs::const_val(b));
                match (op, c) {
                    (BinOp::And, _) if y.0 >= 0 => (0, if x.0 >= 0 { x.1.min(y.1) } else { y.1 }),
                    (BinOp::And, _) if x.0 >= 0 => (0, x.1),
                    (BinOp::Or | BinOp::Xor, _) if x.0 >= 0 && y.0 >= 0 => (0, (1i128 << (128 - x.1.max(y.1).leading_zeros())) - 1),
                    (BinOp::Shr, Some(c)) if (0..64).contains(&c) => (x.0 >> c, x.1 >> c),
                    (BinOp::Shl, Some(c)) if (0..63).contains(&c) => fits(x.0 << c, x.1 << c),
                    (BinOp::Mod, Some(c)) if c > 0 => (0, c - 1),
                    (BinOp::FloorDiv, Some(c)) if c > 0 => (x.0.div_euclid(c), x.1.div_euclid(c)),
                    (BinOp::Add | BinOp::WAdd, _) => fits(x.0 + y.0, x.1 + y.1),
                    (BinOp::Sub | BinOp::WSub, _) => fits(x.0 - y.1, x.1 - y.0),
                    (BinOp::Mul | BinOp::WMul, _) => {
                        let v = [x.0 * y.0, x.0 * y.1, x.1 * y.0, x.1 * y.1];
                        fits(*v.iter().min().unwrap(), *v.iter().max().unwrap())
                    }
                    _ => all,
                }
            }
            TX::Op("min2", v) => {
                let (x, y) = (of(&v[0]), of(&v[1]));
                (x.0.min(y.0), x.1.min(y.1))
            }
            TX::Op("max2", v) => {
                let (x, y) = (of(&v[0]), of(&v[1]));
                (x.0.max(y.0), x.1.max(y.1))
            }
            TX::Cond(_, a, b) => {
                let (x, y) = (of(a), of(b));
                (x.0.min(y.0), x.1.max(y.1))
            }
            _ => all,
        }
    }

    /// Is this arithmetic on numbers whose results go into lists, which the C compiler can turn into vectors as soon as no index is tested in it?
    /// Then it is worth to write the loop a second time, even a long one.
    pub fn smooth(&self, b: &[TS]) -> bool {
        let (ok, stores) = (std::cell::Cell::new(true), std::cell::Cell::new(false));
        stmts::deep(b, &mut |e| {
            let good = match &e.k {
                TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::Local(_) | TX::Global { .. } | TX::Field(..) | TX::Index(..) | TX::Num(_) | TX::Cmp(..) | TX::Neg(_) | TX::Inv(_) | TX::Not(_) => true,
                TX::And(..) | TX::Or(..) | TX::Truthy(_) | TX::Cond(..) | TX::Block(..) => true,
                TX::Bin(op, _, d) => !matches!(op, BinOp::FloorDiv | BinOp::Mod | BinOp::Pow) || exprs::const_val(d).is_some(),
                TX::Op(n, _) => matches!(*n, "len" | "min2" | "max2" | "abs"),
                TX::CallExtern(i, _) => matches!(self.math_name(*i), Some("sqrt" | "fabs")),
                _ => false,
            };
            ok.set(ok.get() && good);
        }, &mut |s| match &s.k {
            SX::Set(p, _) | SX::Aug(p, ..) => stores.set(stores.get() || matches!(p.k, TX::Index(..))),
            SX::Block(_) => {}
            _ => ok.set(false),
        });
        ok.get() && stores.get()
    }
}

/// What the places of a loop depend on
pub struct Moves<'a> {
    /// The variables of the loop, with their steps (Some(None): not even)
    pub vars: &'a dyn Fn(LocalId) -> Option<Option<i64>>,
    /// Those that every round sets once, before it reads them
    pub defs: HashMap<LocalId, &'a TE>,
    /// Lists in which it replaces elements
    stored: Vec<&'a TE>,
    /// It is not decided yet which indices are tested in front of the loop.
    early: bool,
}
impl<'a> Moves<'a> {
    pub fn new(vars: &'a dyn Fn(LocalId) -> Option<Option<i64>>, b: &'a [TS], early: bool) -> Self {
        fn lists<'a>(b: &'a [TS], out: &mut Vec<&'a TE>) {
            for s in b {
                match &s.k {
                    SX::Set(TE { k: TX::Index(l, _), .. }, _) | SX::Aug(TE { k: TX::Index(l, _), .. }, ..) => out.push(l),
                    SX::Block(b) => lists(b, out),
                    SX::If(_, a, b) => {
                        lists(a, out);
                        lists(b, out);
                    }
                    _ => {}
                }
            }
        }
        let mut stored = vec![];
        lists(b, &mut stored);
        Moves { vars, defs: set_once(b), stored, early }
    }
}

/// The variables that a round sets exactly once, at the top level of the body, and to what
fn set_once(b: &[TS]) -> HashMap<LocalId, &TE> {
    let mut times: HashMap<LocalId, u32> = HashMap::new();
    ranges::assigned(b, &mut |l| *times.entry(l).or_default() += 1);
    fn top<'a>(b: &'a [TS], out: &mut HashMap<LocalId, &'a TE>) {
        for s in b {
            match &s.k {
                SX::Set(TE { k: TX::Local(l), .. }, v) => drop(out.insert(*l, v)),
                SX::Block(b) => top(b, out),
                _ => {}
            }
        }
    }
    let mut out = HashMap::new();
    top(b, &mut out);
    out.retain(|l, _| times.get(l) == Some(&1));
    out
}
