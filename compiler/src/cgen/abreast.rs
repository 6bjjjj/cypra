//! Sums of rows, several rows abreast. In
//!
//!     for i in range(n):
//!         s = 0.0
//!         for j, x in enumerate(v): s += x / a(i, j)
//!         out.append(s)
//!
//! the additions of one sum have an order, so that the C compiler can divide in vectors but has to add one number after the other. The sums of
//! different i have nothing to do with one another: SIDE of them run at the same time, one in each lane of the vectors, and every sum still gets its
//! own additions in its own order. The result is the same to the last bit. apart.rs does this for loops that store into places that are known in
//! front (`c[i, j] = s`), and only when nothing in them may raise. Here the results are appended one after the other when all SIDE sums are ready,
//! (or stored, `out[i] = s`), and whole numbers may be computed on the way: with 32 bits, twice as many to a vector.
//!
//! When may that be done?
//! * The head of a round and its inner loop only set variables of their own, from numbers, variables and the elements that the inner loop goes over.
//!   So nothing can be seen of a round before its `append`, which runs in the order of the rounds.
//! * The list that grows is another one than those that the inner loop goes over: that is asked in front of the loop when the types are the same.
//! * Whole numbers: `most_for` looks for the largest M, so that no operation leaves 32 bits while all counters and unchanged variables are in 0 .. M.
//!   Whether they are is tested in front (variables) and for each group of columns (counters).
//! * A divisor that is 0 is remembered. Then the SIDE rounds count for nothing, and the ordinary loop behind takes over at the first of them and raises
//!   at the right place.
//! CYPRA_LANES=off switches this off, too.
use super::apart::root;
use super::stmts::each_expr;
use super::*;
use crate::ast::BinOp;

/// Rounds at a time
const SIDE: usize = 64;
/// Rounds of the inner loop in one pass over the lanes: the sums are loaded and stored once for all of them.
const COLUMNS: usize = 4;

type Spans = HashMap<LocalId, (i128, i128)>;

/// The parts of the outer loop's body
struct Rows<'a> {
    head: Vec<&'a TS>,
    srcs: &'a [LoopSrc],
    inner: Vec<&'a TS>,
    list: &'a TE,
    tail: &'a TS,
    /// Variables that keep a float from one round of the inner loop to the next
    sums: Vec<LocalId>,
    /// Variables that a round of the inner loop sets before it uses them
    temps: Vec<LocalId>,
    /// Whole numbers that have to be in 0 .. M: the counters of the inner loop, and variables that nothing here changes
    counters: Vec<LocalId>,
    fixed: Vec<LocalId>,
}

fn flat<'a>(b: &'a [TS], out: &mut Vec<&'a TS>) {
    for s in b { if let SX::Block(x) = &s.k { flat(x, out) } else { out.push(s) } }
}

impl Gen<'_> {
    fn long_int(&self, t: Ty) -> bool { self.k(t) == TyK::Int(IntK::I64) }
    fn a_float(&self, t: Ty) -> bool { self.k(t) == TyK::F64 }
    /// A variable of this function alone, which a lane may have a copy of
    fn own_local(&self, l: LocalId) -> bool {
        let x = &self.f.locals[l as usize];
        x.store == Store::Plain && !x.flag && !self.f.esc.contains(&l) && !self.by_ref.contains(&(self.f.inst, l)) && (self.long_int(x.ty) || self.a_float(x.ty))
    }

    /// Only numbers, variables and arithmetic that cannot raise, apart from a division of floats? `seen` collects the variables.
    fn lane_numbers(&self, e: &TE, seen: &mut HashSet<LocalId>) -> bool {
        if !self.long_int(e.ty) && !self.a_float(e.ty) { return false; }
        match &e.k {
            TX::Int(_) | TX::Float(_) => true,
            TX::Local(l) => { seen.insert(*l); self.own_local(*l) }
            TX::Num(x) | TX::Neg(x) => self.lane_numbers(x, seen),
            TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul, a, b) => self.lane_numbers(a, seen) && self.lane_numbers(b, seen),
            TX::Bin(BinOp::Div, a, b) => (self.a_float(a.ty) || self.a_float(b.ty)) && self.lane_numbers(a, seen) && self.lane_numbers(b, seen),
            TX::Bin(BinOp::FloorDiv, a, b) if self.long_int(e.ty) => exprs::const_val(b).is_some_and(|c| c > 0 && c < 1 << 31) && self.lane_numbers(a, seen),
            TX::Bin(BinOp::Shr, a, b) if self.long_int(e.ty) => exprs::const_val(b).is_some_and(|c| (0..31).contains(&c)) && self.lane_numbers(a, seen),
            _ => false,
        }
    }
    /// The bounds of a whole number, and None when it or a part of it may leave 32 bits. For floats only the parts count.
    fn within(&self, e: &TE, at: &Spans) -> Option<(i128, i128)> {
        let int = self.long_int(e.ty);
        let r = match &e.k {
            TX::Int(_) => { let v = i128::from(exprs::const_val(e)?); (v, v) }
            TX::Float(_) => (0, 0),
            TX::Local(l) => if int { *at.get(l)? } else { (0, 0) },
            TX::Num(x) => { let r = self.within(x, at)?; if int && !self.long_int(x.ty) { return None; } r }
            TX::Neg(x) => { let (a, b) = self.within(x, at)?; (-b, -a) }
            TX::Bin(op, a, b) => {
                let ((a, a_), (b, b_)) = (self.within(a, at)?, self.within(b, at)?);
                match op {
                    _ if !int => (0, 0),
                    BinOp::Add => (a + b, a_ + b_),
                    BinOp::Sub => (a - b_, a_ - b),
                    BinOp::Mul => { let v = [a * b, a * b_, a_ * b, a_ * b_]; (*v.iter().min()?, *v.iter().max()?) }
                    BinOp::FloorDiv => (a.div_euclid(b), a_.div_euclid(b)),
                    BinOp::Shr => (a >> b, a_ >> b),
                    _ => return None,
                }
            }
            _ => return None,
        };
        let r = if int { r } else { (0, 0) };
        (r.0 >= i32::MIN as i128 && r.1 <= i32::MAX as i128).then_some(r)
    }
    /// Do all numbers stay within 32 bits when the variables `free` are in 0 .. most? Then the bounds of the variables that are set, too.
    fn all_within(&self, r: &Rows, v: LocalId, most: i128) -> Option<Spans> {
        let mut at: Spans = r.counters.iter().chain(&r.fixed).chain([&v]).map(|l| (*l, (0, most))).collect();
        for s in r.head.iter().chain(&r.inner) {
            let (SX::Set(p, e) | SX::Aug(p, _, e)) = &s.k else { return None };
            let x = self.within(e, &at)?;
            if let (TX::Local(l), true) = (&p.k, self.long_int(p.ty)) { at.insert(*l, x); }
        }
        Some(at)
    }

    /// Is this the loop at the top of this file? `v`: its variable
    fn find_rows<'a>(&self, v: LocalId, b: &'a [TS]) -> Option<Rows<'a>> {
        let mut all = vec![];
        flat(b, &mut all);
        let at = all.iter().position(|s| matches!(s.k, SX::For(..)))?;
        let [tail] = all[at + 1..] else { return None };
        let SX::For(srcs, inner, els) = &all[at].k else { return None };
        let (list, value) = match &tail.k {
            SX::Expr(TE { k: TX::Op("list.append", a), .. }) if a.len() == 2 => (&a[0], &a[1]),
            SX::Set(TE { k: TX::Index(l, i), .. }, x) if matches!(i.k, TX::Local(i) if i == v) => (&**l, x),
            _ => return None,
        };
        if !matches!(self.c.t.k(list.ty), TyK::List(_)) { return None; }
        if !els.is_empty() || !self.own_local(v) || !matches!(list.k, TX::Local(_)) || !self.a_float(value.ty) { return None; }
        let mut r = Rows { head: all[..at].to_vec(), srcs, inner: vec![], list, tail, sums: vec![], temps: vec![], counters: vec![], fixed: vec![] };
        flat(inner, &mut r.inner);
        if r.head.is_empty() || r.inner.is_empty() || r.head.len() + r.inner.len() > 12 { return None; }
        let mut seen = HashSet::new();
        // the head gives every sum its first value
        for s in &r.head {
            let SX::Set(TE { k: TX::Local(l), .. }, e) = &s.k else { return None };
            if !self.own_local(*l) || !self.a_float(self.f.locals[*l as usize].ty) || *l == v || r.sums.contains(l) || !self.lane_numbers(e, &mut seen) { return None; }
            // a division there could raise after a block that does not count
            let mut divides = false;
            each_expr(e, &mut |x| divides |= matches!(x.k, TX::Bin(BinOp::Div, ..)));
            if divides { return None; }
            r.sums.push(*l);
            if r.sums.iter().any(|x| seen.contains(x)) { return None; }
        }
        // the inner loop goes over ranges, lists of floats and counts
        let mut ends = false;
        for s in srcs {
            let [x] = s.vars[..] else { return None };
            let mut own = x != u32::MAX;
            match s.kind {
                Src::Range if exprs::const_val(&s.e[0]).is_some_and(|c| c >= 0) && exprs::const_val(&s.e[2]) == Some(1) => {
                    let mut of = HashSet::new();
                    // evaluated once for all lanes, as an ordinary number
                    if !(matches!(&s.e[1].k, TX::Op("len", y) if matches!(y[0].k, TX::Local(_))) || matches!(s.e[1].k, TX::Int(_) | TX::Local(_)) && self.lane_numbers(&s.e[1], &mut of)) { return None; }
                    ends = true;
                }
                Src::Count if exprs::const_val(&s.e[0]).is_some_and(|c| c >= 0) => {}
                Src::List if matches!(s.e[0].k, TX::Local(_)) && matches!(self.c.t.k(s.e[0].ty), TyK::List(t) if self.a_float(*t)) => { ends = true; own = false; }
                _ => return None,
            }
            if x == u32::MAX { continue; }
            if !self.own_local(x) || x == v || r.sums.contains(&x) || r.temps.contains(&x) || r.counters.contains(&x) || seen.contains(&x) { return None; }
            if own { r.counters.push(x) } else { r.temps.push(x) }
        }
        if !ends { return None; }
        let loops = r.temps.len();
        let mut adds = false;
        for s in &r.inner {
            let (p, e, more) = match &s.k {
                SX::Set(p, e) => (p, e, false),
                SX::Aug(p, BinOp::Add | BinOp::Sub | BinOp::Mul, e) => (p, e, true),
                _ => return None,
            };
            let TX::Local(l) = p.k else { return None };
            let mut now = HashSet::new();
            if !self.own_local(l) || !self.lane_numbers(e, &mut now) || l == v || r.counters.contains(&l) || r.temps[..loops].contains(&l) { return None; }
            if r.sums.contains(&l) {
                adds = true;
            } else if more || now.contains(&l) || seen.contains(&l) {
                return None; // it carries something from round to round
            } else if !r.temps.contains(&l) {
                r.temps.push(l);
            }
            seen.extend(now);
        }
        if !adds { return None; }
        // what is appended is made of the sums, which the ordinary generator writes
        let mut of = HashSet::new();
        if !self.lane_numbers(value, &mut of) || of.iter().any(|l| r.temps.contains(l) || r.counters.contains(l)) { return None; }
        // nobody else sets what is read here
        for l in &seen {
            if *l != v && self.long_int(self.f.locals[*l as usize].ty) && !r.temps.contains(l) && !r.counters.contains(l) { r.fixed.push(*l); }
        }
        r.fixed.sort();
        // a list that is gone over, or the number of rounds, must not be something that the loop sets
        let sets = |l: LocalId| l == v || r.sums.contains(&l) || r.temps.contains(&l) || r.counters.contains(&l);
        let mut still = root(list).is_some_and(|(l, _)| !sets(l));
        for s in srcs { for e in &s.e { each_expr(e, &mut |x| if let TX::Local(l) = x.k { still &= !sets(l) }); } }
        // the length of the list that grows is not a number of rounds
        for s in srcs { if s.kind == Src::Range { each_expr(&s.e[1], &mut |x| if let TX::Local(l) = x.k { still &= !matches!(self.c.t.k(self.f.locals[l as usize].ty), TyK::List(_)) || self.c.t.sh(x.ty) != self.c.t.sh(list.ty) }); } }
        still.then_some(r)
    }

    /// In front of the ordinary loop `for v in range(lo, hi)`: blocks of SIDE rounds abreast. What they leave, the ordinary loop does.
    pub(super) fn rows_abreast(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], b: &[TS], els: &[TS]) {
        if self.f.gen || self.f.lane || self.f.side || self.f.card || self.f.loose.is_some() || !els.is_empty() || std::env::var("CYPRA_LANES").is_ok_and(|x| x == "off") { return; }
        let ([s], [cond]) = (srcs, conds) else { return };
        let (Some(v), Some((lo, hi))) = (self.counting(s), cond.split_once(" < ")) else { return };
        if cond.contains(['?', '(']) { return; }
        let Some(rows) = self.find_rows(v, b) else { return };
        // apart.rs keeps more in its registers when nothing but floats is computed and the results are only stored
        if matches!(rows.tail.k, SX::Set(..)) && self.could_go_side_by_side(srcs, b, els) { return; }
        // the largest bound for the variables
        let (mut least, mut most) = (0i128, i32::MAX as i128);
        if self.all_within(&rows, v, 4095).is_none() { return; }
        while least < most {
            let m = (least + most + 1) / 2;
            if self.all_within(&rows, v, m).is_some() { least = m } else { most = m - 1 }
        }
        let Some(spans) = self.all_within(&rows, v, most) else { return };
        let saved = self.f.locals.clone();
        let still = self.f.still.len();
        let text = self.write_rows(&rows, v, lo, most, &spans);
        self.f.loose = None;
        self.f.locals = saved;
        self.f.still.truncate(still);
        self.f.counter = None;
        let Some(text) = text else { return };
        let mut tests: Vec<String> = rows.fixed.iter().map(|l| format!("(u64){} <= {most}ULL", self.var(*l))).collect();
        for s in rows.srcs {
            // (a range with too many numbers would raise)
            if let (Src::Range, TX::Local(n)) = (s.kind, &s.e.get(1).unwrap_or(&s.e[0]).k) { tests.push(format!("(u64){} <= {most}ULL", self.var(*n))); }
            if s.kind == Src::List && self.c.t.sh(s.e[0].ty) == self.c.t.sh(rows.list.ty) {
                let (x, y) = (self.ex(&s.e[0]), self.ex(rows.list));
                tests.push(format!("(void*){x} != (void*){y}"));
            }
        }
        // after the loop the variables hold what the last round has left in them
        let mut sets: HashSet<LocalId> = rows.sums.iter().chain(&rows.temps).chain(&rows.counters).copied().collect();
        sets.insert(v);
        let after = self.f.body_now.is_none() || self.used_outside(b, &sets);
        // an exception while a list grows would show the values of these variables in the wrong round
        if after && rows.temps.iter().any(|l| !rows.srcs.iter().any(|s| s.vars.contains(l))) { return; }
        let n = self.id();
        tests.push(format!("{lo} >= 0"));
        writeln!(o, "if ({}) {{ const i64 e{n} = {};\nfor (; {lo} < e{n} && e{n} - {lo} >= {SIDE} && {lo} <= {most}LL - {SIDE}; {lo} += {SIDE}) {{\n{text}}}\n}}", tests.join(" && "), if after { format!("{hi} > 0 ? {hi} - 1 : 0") } else { hi.to_string() }).unwrap();
    }

    fn write_rows(&mut self, r: &Rows, v: LocalId, first: &str, most: i128, spans: &Spans) -> Option<String> {
        let id = self.id();
        let mut o = format!("u64 m{id} = 0;\n");
        for s in &r.sums { writeln!(o, "f64 s{id}_{s}[{SIDE}];").unwrap(); }
        // the inner loop's counters, conditions and steps, for all lanes together
        let (mut conds, mut pre, mut steps) = (vec![], String::new(), vec![]);
        let mut begin = String::new();
        for s in r.srcs {
            if s.kind == Src::List { self.f.still.push((s as *const LoopSrc, false)); } // nothing in here changes a list
            self.source(&mut begin, s, &mut conds, &mut pre, &mut steps);
        }
        self.f.counter = None;
        cores::without_limits(&mut pre);
        let mut four = vec![];
        for c in &conds {
            let (a, z) = c.split_once(" < ")?;
            if c.contains(['?', '(']) { return None; }
            four.push(format!("{a} < {z} && {z} - {a} >= {COLUMNS}"));
        }
        if conds.is_empty() || steps.len() != r.srcs.len() || !steps.iter().all(|s| s.ends_with("++")) { return None; }
        // what each round of the inner loop gives to the lanes
        let given: Vec<LocalId> = r.srcs.iter().map(|s| s.vars[0]).filter(|x| *x != u32::MAX).collect();
        let wide = |l: LocalId| format!("v{l}");
        if given.iter().any(|l| self.var(*l) != wide(*l)) || self.var(v) != wide(v) || r.sums.iter().any(|l| self.var(*l) != wide(*l)) { return None; }

        // from here on whole numbers have 32 bits
        let ints: Vec<LocalId> = r.temps.iter().chain(&r.counters).chain(&r.fixed).copied().chain([v]).filter(|l| self.long_int(self.f.locals[*l as usize].ty)).collect();
        for l in &ints {
            let (a, z) = *spans.get(l)?;
            self.f.locals[*l as usize].bits = 128 - a.unsigned_abs().max(z.unsigned_abs()).leading_zeros();
        }
        self.f.loose = Some(blocks::Loose::narrow(id, ints.iter().copied().filter(|l| !r.fixed.contains(l)).collect()));
        let mut enter = format!("const i32 v{v}n = (i32){first} + l_; (void)v{v}n;\n");
        for l in &r.fixed { self.f.loose.as_mut()?.small.as_mut()?.insert(*l); writeln!(enter, "const i32 v{l}n = (i32)v{l};").unwrap(); }
        let mut head = enter.clone();
        for s in &r.sums { writeln!(head, "f64 v{s};").unwrap(); }
        for s in &r.head { self.stmt(&mut head, s); }
        for s in &r.sums { writeln!(head, "s{id}_{s}[l_] = v{s};").unwrap(); }
        let mut one = String::new();
        for l in r.temps.iter().filter(|l| !given.contains(l)) { writeln!(one, "{} v{l}{};", if ints.contains(l) { "i32" } else { "f64" }, if ints.contains(l) { "n" } else { "" }).unwrap(); }
        for s in &r.inner { self.stmt(&mut one, s); }
        self.f.loose = None;
        let of = |q: usize| -> String {
            given.iter().map(|l| if ints.contains(l) { format!("const i32 v{l}n = g{id}_{l}_{q}; (void)v{l}n; ") } else { format!("const f64 v{l} = g{id}_{l}_{q}; (void)v{l}; ") }).collect()
        };
        // takes the next round's values, and looks whether the counters are small enough
        let take = |q: usize, step: bool| -> String {
            let mut t = pre.clone();
            for l in &r.counters { writeln!(t, "if (CY_UNLIKELY((u64)v{l} > {most}ULL)) {{ m{id} = 1; break; }}").unwrap(); }
            for l in &given { writeln!(t, "const {} g{id}_{l}_{q} = {}v{l};", if ints.contains(l) { "i32" } else { "f64" }, if ints.contains(l) { "(i32)" } else { "" }).unwrap(); }
            if step { writeln!(t, "{};", steps.join("; ")).unwrap(); }
            t
        };
        let (load, store): (String, String) = (r.sums.iter().map(|s| format!("f64 v{s} = s{id}_{s}[l_];\n")).collect(), r.sums.iter().map(|s| format!("s{id}_{s}[l_] = v{s};\n")).collect());
        let round = |n: usize| -> String { (0..n).map(|q| format!("{{ {}\n{one}}}\n", of(q))).collect() };
        let lanes = |body: &str| format!("for (int l_ = 0; l_ < {SIDE}; l_++) {{\n{enter}{load}{body}{store}}}\n");
        if !self.lane_text(&head) || !self.lane_text(&one) { return None; }
        writeln!(o, "for (int l_ = 0; l_ < {SIDE}; l_++) {{\n{head}}}\n{{\n{begin}for (; {};) {{\n{}{}}}", four.join(" && "), (0..COLUMNS).map(|q| take(q, true)).collect::<String>(), lanes(&round(COLUMNS))).unwrap();
        writeln!(o, "if (!m{id}) for (; {}; {}) {{\n{}{}}}\n}}", conds.join(" && "), steps.join(", "), take(0, false), lanes(&round(1))).unwrap();
        writeln!(o, "if (CY_UNLIKELY(m{id})) break;").unwrap();
        // the results, one after the other, with the ordinary variables
        writeln!(o, "for (int l_ = 0; l_ < {SIDE}; l_++) {{\nv{v} = {first} + l_;").unwrap();
        for s in &r.sums { writeln!(o, "v{s} = s{id}_{s}[l_];").unwrap(); }
        let mut last = String::new();
        self.stmt(&mut last, r.tail);
        // it may only leave the loops by raising
        if units::words(&last).iter().any(|(a, b)| matches!(&last[*a as usize..*b as usize], "break" | "continue" | "return" | "goto")) { return None; }
        o.push_str(&last);
        o.push_str("}\n");
        Some(o)
    }
}
