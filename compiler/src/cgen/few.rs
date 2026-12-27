//! Loops with a few rounds over constants: `for d in (1, -1, 16, -16): if board[square + d] == want: ...`, the neighbours of a place, the
//! directions of a piece. A test for each index in front of such a loop would be too much (nest.rs), but indices that are the same variable plus
//! something between a and b need only one test together: is variable + a .. variable + b inside of the list? If it is, a version of the loop runs
//! that has no checks for these places and sums, and otherwise the ordinary one, which raises at the right place.
//!
//! What every round reads decides whether that is worth it: it is read anyway, so the test will say yes. `s = square + d; while board[s] == 0: s += d`
//! knows its first place in the same way, and tests the others while it runs.
//!
//! The C compiler unrolls loops over constant tables: in every copy of the body the number is known.
use super::nest::{Nest, Place};
use super::*;
use crate::ast::BinOp;

/// Rounds of a loop that is written this way
const MOST: i64 = 8;
/// Nodes of a body that is written twice, and of all copies of an unrolled one
const HEAVY: u32 = 160;
const COPIES: u32 = 800;
/// The same for a table of tables, all of them together
const ROWS: u32 = 2000;
/// What needs more code than other nodes: a list may have to grow, and around a call more copies are of no use
const APPEND: u32 = 12;
const CALL: u32 = 30;
/// Sums of small numbers stay far from any limit.
const FAR: i128 = 1 << 40;

/// `base + something between lo and hi`; without a base only the number
#[derive(Clone, Copy)]
struct Near {
    base: Option<LocalId>,
    lo: i128,
    hi: i128,
}
/// The variables that this round has set to such a number
type Env = HashMap<LocalId, Near>;

struct Spot {
    list: *const TE,
    index: *const TE,
    at: Near,
    /// Not in every round
    maybe: bool,
    /// The first evaluation of the condition of this loop
    first: Option<*const TS>,
}
struct Look {
    /// The variable of the loop
    var: LocalId,
    written: HashSet<LocalId>,
    changes: changes::Changes,
    spots: Vec<Spot>,
    /// Sums with a base
    sums: Vec<(*const TE, LocalId)>,
    ok: bool,
}

impl Gen<'_> {
    pub fn table_loop(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS], els: &[TS]) -> bool {
        let ([s], false) = (srcs, self.f.gen || self.f.card || self.f.loose.is_some() || self.f.nests.len() > 3 || self.sites.check) else { return false };
        let Some(rounds) = self.table_rounds(s) else { return false };
        let v = match s.vars[..] {
            [v] if v != u32::MAX && self.f.locals[v as usize].store == Store::Plain && !self.f.esc.contains(&v) => v,
            _ => return false,
        };
        let Some((written, changes, weight)) = self.few_body(b, v) else { return false };
        if weight > HEAVY {
            return false;
        }
        let mut k = Look { var: v, written, changes, spots: vec![], sums: vec![], ok: true };
        self.look_block(&mut k, b, &mut Env::new(), false);
        if !k.ok {
            return false;
        }
        // one test for all places of a list with the same base
        let mut groups: Vec<(LocalId, String, String, i128, i128, Vec<usize>)> = vec![];
        for maybe in [false, true] {
            for (n, x) in k.spots.iter().enumerate().filter(|x| x.1.maybe == maybe) {
                // SAFETY: a node of the body, which stays where it is
                let list = unsafe { &*x.list };
                let (base, text) = (x.at.base.unwrap(), self.ex(list));
                let (len, data) = self.list_parts(list, &text);
                match groups.iter_mut().find(|g| g.0 == base && g.2 == data) {
                    Some(g) => {
                        (g.3, g.4) = (g.3.min(x.at.lo), g.4.max(x.at.hi));
                        g.5.push(n);
                    }
                    None if !maybe => groups.push((base, len, data, x.at.lo, x.at.hi, vec![n])),
                    None => {}
                }
            }
        }
        groups.retain(|g| g.1.trim_end_matches('L').parse::<i128>().map_or(true, |n| g.4 - g.3 < n));
        let always = |g: &(LocalId, String, String, i128, i128, Vec<usize>)| g.5.iter().filter(|n| !k.spots[**n].maybe).count() as i64;
        let sums = k.sums.iter().filter(|x| groups.iter().any(|g| g.0 == x.1)).count() as i64;
        // a check is two instructions for each round, a test in front of the loop about three
        let (gain, price) = (groups.iter().map(always).sum::<i64>() * 2 + sums, groups.len() as i64 * 3);
        if groups.is_empty() || gain * rounds < price * 3 {
            return false;
        }
        let mut nest = Nest::default();
        for g in &groups {
            for n in &g.5 {
                let x = &k.spots[*n];
                let place = Place::Inside(g.2.clone());
                match x.first {
                    Some(s) => drop(nest.firsts.entry(s).or_default().insert(x.index, place)),
                    None => drop(nest.places.insert(x.index, place)),
                }
            }
        }
        nest.plain.extend(k.sums.iter().filter(|x| groups.iter().any(|g| g.0 == x.1)).map(|x| x.0));
        let test: Vec<String> = groups.iter().map(|(v, len, _, lo, hi, _)| {
            let (v, wide) = (self.var(*v), hi - lo);
            match len.trim_end_matches('L').parse::<i128>() {
                Ok(n) => format!("(u64){v} + (u64)({lo}LL) < {}ull", n - wide),
                _ => format!("{len} > {wide}LL && (u64){v} + (u64)({lo}LL) < (u64)({len} - {wide}LL)"),
            }
        }).collect();
        writeln!(o, "if (CY_LIKELY({})) {{", test.join(" && ")).unwrap();
        self.f.nests.push(nest);
        self.any_loop(o, srcs, b, els, "");
        self.f.nests.pop();
        o.push_str("} else {\nbg_slow_way();\n");
        self.f.rolled += 1;
        self.any_loop(o, srcs, b, els, "");
        self.f.rolled -= 1;
        o.push_str("}\n");
        true
    }

    /// A `while` loop whose condition is known to read elements that exist when it is evaluated for the first time
    pub fn first_checked(&mut self, o: &mut String, s: &TS, c: &TE, b: &[TS]) -> bool {
        let Some(places) = self.f.nests.iter().rev().find_map(|n| n.firsts.get(&(s as *const TS)).cloned()) else { return false };
        let held = self.hold_lists(o, s);
        let mut nest = Nest::default();
        nest.places = places;
        self.f.nests.push(nest);
        let first = self.ex(c);
        self.f.nests.pop();
        writeln!(o, "if ({first}) do {{").unwrap();
        self.f.loops.push(LoopLabel { cleanups: self.f.cleanups.len(), brk: None });
        self.block(o, b);
        self.f.loops.pop();
        let c = self.ex(c);
        writeln!(o, "}} while ({c});").unwrap();
        self.let_go(o, held);
        true
    }

    /// How often a loop over range(...) or reversed(range(...)) with constant bounds runs
    fn range_rounds(&self, s: &LoopSrc) -> Option<i64> {
        let known = |e: &TE| self.span_of(e).filter(|x| x.0 == x.1).map(|x| x.0).or_else(|| super::exprs::const_val(e));
        let (from, to, step) = (known(&s.e[0])?, known(&s.e[1])?, known(&s.e[2])?);
        let n = if step > 0 { (to - from + step - 1).div_euclid(step) } else { return None };
        (2..=MOST as i128).contains(&n).then_some(n as i64)
    }
    /// Is this variable the amount of a shift, as in `byte >> bit & 1`? In a copy of the body for each round the amount is a constant: nothing has to be
    /// tested, and the bit is one of the instruction.
    fn shifts_by(&self, b: &[TS], v: LocalId) -> bool {
        let found = std::cell::Cell::new(false);
        super::stmts::deep(b, &mut |e| if let TX::Bin(BinOp::Shr | BinOp::Shl, _, by) = &e.k { found.set(found.get() || matches!(by.k, TX::Local(l) if l == v)) }, &mut |_| {});
        v != u32::MAX && found.get()
    }
    /// How often a loop over constants runs: exactly, or at most
    fn table_rounds(&self, s: &LoopSrc) -> Option<i64> {
        if s.kind == Src::Range {
            return self.range_rounds(s);
        }
        if s.kind != Src::List || !matches!(self.c.t.k(s.e[0].ty), TyK::List(t) if self.c.t.sh(*t) == INT) {
            return None;
        }
        let n = match &s.e[0].k {
            TX::List(v) if v.iter().all(|x| self.is_constant(x)) => v.len(),
            _ => self.constant_items(&s.e[0]).map(|v| v.len()).or_else(|| self.constant_rows(&s.e[0]).map(|r| r.0))?,
        } as i64;
        (2..=MOST).contains(&n).then_some(n)
    }
    /// In front of `for (...)`: makes the C compiler write a loop over a small constant table once for each element. Not as a line with `#`:
    /// units.rs and wide.rs keep their hands off code with such lines.
    pub fn unrolled(&self, srcs: &[LoopSrc], b: &[TS]) -> String {
        let [s] = srcs else { return String::new() };
        // a directive cannot be a part of an expression, which may be the argument of a macro
        if self.f.gen || self.f.card || self.f.rolled > 0 || self.f.inner > 0 || self.f.loose.is_some() || !matches!(s.kind, Src::List | Src::Range | Src::RevRange) || self.c.inits.contains(&self.f.inst) {
            return String::new();
        }
        let n = match &s.e[0].k {
            _ if s.kind != Src::List => self.range_rounds(s).filter(|n| *n <= if s.vars.first().is_some_and(|v| self.shifts_by(b, *v)) { MOST } else { 4 }).unwrap_or(0) as usize,
            TX::List(v) if v.iter().all(|x| self.is_constant(x)) => v.len(),
            _ => match self.constant_items(&s.e[0]) {
                Some(v) => v.len(),
                None => return String::new(),
            },
        } as i64;
        let Some((_, _, weight)) = (2..=MOST).contains(&n).then(|| self.body(b, u32::MAX)).flatten() else { return String::new() };
        if weight * n as u32 > COPIES { String::new() } else { format!("_Pragma(\"GCC unroll {n}\")\n") }
    }
    /// `for d in ways[kind]` over a table of small constant lists: a loop for each of the lists, whose numbers and length are known.
    pub fn row_loops(&mut self, o: &mut String, srcs: &[LoopSrc], b: &[TS], els: &[TS]) -> bool {
        let [s] = srcs else { return false };
        let TX::Index(table, at) = &s.e[0].k else { return false };
        // The loops stand in a `switch` of C, and the `else` behind each of them would, too: a `break` there has to leave the loop of the program around all this.
        if !els.is_empty() { return false; }
        if self.f.gen || self.f.card || self.f.rolled > 0 || self.f.inner > 0 || self.f.loose.is_some() || self.sites.check || s.kind != Src::List || s.vars.len() != 1 || s.vars[0] == u32::MAX || !self.harmless(table)
            || self.c.inits.contains(&self.f.inst) || !matches!(self.c.t.k(s.e[0].ty), TyK::List(t) if self.c.t.sh(*t) == INT) {
            return false;
        }
        let Some((most, ..)) = self.constant_rows(&s.e[0]).filter(|r| r.0 as i64 <= MOST) else { return false };
        let Some((_, _, weight)) = self.few_body(b, s.vars[0]) else { return false };
        let Some(rows) = self.row_tables(table) else { return false };
        let mut kinds: Vec<(String, i64, Vec<usize>)> = vec![];
        for (k, (name, n)) in rows.iter().enumerate() {
            match kinds.iter_mut().find(|x| x.0 == *name) {
                Some(x) => x.2.push(k),
                None => kinds.push((name.clone(), *n, vec![k])),
            }
        }
        if weight * most as u32 > COPIES || weight * kinds.iter().map(|x| x.1 as u32).sum::<u32>() > ROWS {
            return false;
        }
        let (ix, loc) = (self.ex(at), self.loc(s.e[0].sp));
        let ix = match self.index_check(&s.e[0], at) {
            "" => ix,
            f => format!("{f}({ix}, {}LL, {loc})", rows.len()),
        };
        writeln!(o, "switch ({}) {{", ix).unwrap();
        for (name, n, places) in kinds {
            places.iter().for_each(|k| write!(o, "case {k}: ").unwrap());
            let (i, v) = (format!("h{}", self.id()), self.var(s.vars[0]));
            let head = if n > 1 { format!("_Pragma(\"GCC unroll {n}\")\n") } else { String::new() };
            o.push_str("{\n");
            self.loop_with(o, &format!("{head}for (i64 {i} = 0; {i} < {n}LL; {i}++)"), &format!("{v} = {name}[{i}];\n"), b, els);
            o.push_str("} break;\n");
        }
        o.push_str("default: __builtin_unreachable();\n}\n");
        true
    }
    /// What such a body assigns to and changes, and its size; None: it has other `for` loops, or is not made for this
    fn few_body(&self, b: &[TS], v: LocalId) -> Option<(HashSet<LocalId>, changes::Changes, u32)> {
        if self.has_loops(b) { None } else { self.body(b, v) }
    }
    fn has_loops(&self, b: &[TS]) -> bool {
        let found = std::cell::Cell::new(false);
        stmts::deep(b, &mut |_| {}, &mut |s| found.set(found.get() || matches!(s.k, SX::For(..))));
        found.get()
    }
    fn body(&self, b: &[TS], v: LocalId) -> Option<(HashSet<LocalId>, changes::Changes, u32)> {
        let (ok, n) = (std::cell::Cell::new(true), std::cell::Cell::new(0));
        stmts::deep(b, &mut |e| {
            n.set(n.get() + match &e.k {
                TX::Op("list.append", _) => APPEND,
                _ if self.runs_long(e) => CALL,
                _ => 1,
            });
            ok.set(ok.get() && !matches!(e.k, TX::Spawn(_) | TX::MakeItem(..)));
        }, &mut |s| {
            n.set(n.get() + 1);
            ok.set(ok.get() && !matches!(s.k, SX::Try { .. } | SX::Yield(_) | SX::ParFor { .. }));
        });
        let mut set = HashSet::new();
        ranges::assigned(b, &mut |l| drop(set.insert(l)));
        (ok.get() && !set.contains(&v)).then(|| (set, self.total_changes(b), n.get()))
    }

    // ---------------------------------------------------------------- what a round reads

    fn look_block(&mut self, k: &mut Look, b: &[TS], env: &mut Env, maybe: bool) {
        for s in b {
            self.look_stmt(k, s, env, maybe);
        }
    }
    fn look_stmt(&mut self, k: &mut Look, s: &TS, env: &mut Env, maybe: bool) {
        match &s.k {
            SX::Set(TE { k: TX::Local(l), ty, .. }, v) => {
                self.look_expr(k, v, env, maybe);
                let near = if self.c.t.sh(*ty) == INT { self.near_place(k, v, env) } else { None };
                env.remove(l);
                env.extend(near.map(|x| (*l, x)));
            }
            SX::Set(p, v) | SX::Aug(p, _, v) => {
                self.look_expr(k, v, env, maybe);
                self.look_expr(k, p, env, maybe);
                if let TX::Local(l) = p.k {
                    env.remove(&l);
                }
            }
            SX::If(c, a, b) => {
                self.look_expr(k, c, env, maybe);
                self.look_block(k, a, &mut env.clone(), true);
                self.look_block(k, b, &mut env.clone(), true);
                ranges::assigned(std::slice::from_ref(s), &mut |l| drop(env.remove(&l)));
            }
            SX::While(c, a, b) => {
                // what the condition reads when it is evaluated for the first time
                let (from, sums) = (k.spots.len(), k.sums.len());
                self.look_expr(k, c, env, maybe);
                if b.is_empty() && !self.has_region(a) && k.spots.len() > from {
                    k.spots[from..].iter_mut().for_each(|x| x.first = Some(s));
                } else {
                    k.spots.truncate(from);
                }
                k.sums.truncate(sums); // they are only small then
                ranges::assigned(std::slice::from_ref(s), &mut |l| drop(env.remove(&l)));
                self.look_block(k, a, &mut env.clone(), true);
                self.look_block(k, b, &mut env.clone(), true);
            }
            SX::Expr(e) | SX::Return(Some(e)) | SX::Raise(Some(e)) => self.look_expr(k, e, env, maybe),
            SX::Block(b) => self.look_block(k, b, env, maybe),
            SX::Return(None) | SX::Raise(None) | SX::Break | SX::Continue => {}
            _ => k.ok = false,
        }
    }
    fn look_expr(&mut self, k: &mut Look, e: &TE, env: &mut Env, maybe: bool) {
        match &e.k {
            TX::Index(b, i) if matches!(self.c.t.k(b.ty), TyK::List(_)) => {
                self.look_expr(k, b, env, maybe);
                self.look_expr(k, i, env, maybe);
                if self.is_sure(e) || self.nest_has(i) || !self.keeps(k, b) {
                    return;
                }
                if let Some(at) = self.near_place(k, i, env).filter(|x| x.base.is_some()) {
                    k.spots.push(Spot { list: &**b, index: &**i, at, maybe, first: None });
                }
            }
            TX::And(a, b) | TX::Or(a, b) | TX::Coalesce(a, b) => {
                self.look_expr(k, a, env, maybe);
                self.look_expr(k, b, env, true);
            }
            TX::Cond(c, a, b) => {
                self.look_expr(k, c, env, maybe);
                self.look_expr(k, a, env, true);
                self.look_expr(k, b, env, true);
            }
            TX::Walrus(l, x) => {
                self.look_expr(k, x, env, maybe);
                env.remove(l);
            }
            TX::WalrusGlobal(..) | TX::Block(..) => k.ok = false,
            _ => {
                let mut kids: Vec<*const TE> = vec![];
                stmts::walk_expr(e, &mut |x| kids.push(x), &mut |_| {});
                // SAFETY: the pointers refer into `e`
                kids.into_iter().for_each(|x| self.look_expr(k, unsafe { &*x }, env, maybe));
            }
        }
    }

    /// A list that stays the same, with the same length, in all rounds: in a variable, or inside of the object in a variable
    fn keeps(&self, k: &Look, e: &TE) -> bool {
        let still = |e: &TE| matches!(e.k, TX::Local(l) if self.f.locals[l as usize].store == Store::Plain && !self.f.locals[l as usize].flag && !k.written.contains(&l) && !self.f.esc.contains(&l) && !(l == 0 && self.f.self_ptr) && !self.by_ref.contains(&(self.f.inst, l)));
        let facts = self.list_facts(e);
        match &e.k {
            TX::Local(_) => still(e) && (facts.len.is_some() || !k.changes.unknown && !k.changes.sizes.contains(&self.c.t.sh(e.ty))),
            TX::Field(b, i, _) => facts.object && facts.len.is_some() && still(b) && !self.late_somewhere(b.ty, *i),
            _ => false,
        }
    }

    /// `e` as a variable that no round changes plus something small. The sums on the way are noted.
    fn near_place(&self, k: &mut Look, e: &TE, env: &Env) -> Option<Near> {
        let small = |g: &Self, e: &TE| g.span_of(e).filter(|x| x.0 > -FAR && x.1 < FAR).map(|x| Near { base: None, lo: x.0, hi: x.1 });
        if self.c.t.sh(e.ty) != INT {
            return small(self, e);
        }
        match &e.k {
            TX::Int(v) => (v.abs() < FAR).then_some(Near { base: None, lo: *v, hi: *v }),
            TX::Local(l) => {
                if let Some(x) = env.get(l) {
                    return Some(*x);
                }
                // a number that is nearly known is as good as a constant
                let near = small(self, e);
                if *l == k.var || k.written.contains(l) || near.is_some_and(|x| x.hi - x.lo <= 128) {
                    return near;
                }
                let x = &self.f.locals[*l as usize];
                let still = x.store == Store::Plain && !x.flag && !self.f.esc.contains(l) && !self.by_ref.contains(&(self.f.inst, *l));
                still.then_some(Near { base: Some(*l), lo: 0, hi: 0 })
            }
            TX::Bin(op @ (BinOp::Add | BinOp::Sub), a, b) => {
                let (x, y) = (self.near_place(k, a, env), self.near_place(k, b, env));
                let (Some(x), Some(y)) = (x, y) else { return small(self, e) };
                let r = match (op, x.base, y.base) {
                    (BinOp::Add, None, z) | (BinOp::Add, z, None) => Near { base: z, lo: x.lo + y.lo, hi: x.hi + y.hi },
                    (BinOp::Sub, z, None) => Near { base: z, lo: x.lo - y.hi, hi: x.hi - y.lo },
                    _ => return small(self, e),
                };
                if r.lo <= -FAR || r.hi >= FAR {
                    return small(self, e);
                }
                if let (Some(l), false) = (r.base, self.is_sure(e)) {
                    k.sums.push((e, l));
                }
                Some(r)
            }
            _ => small(self, e),
        }
    }
}
