//! A table of values that each come from one list of `a` and one list of `y`, and from a loop over both:
//!
//!     [[value(row, column) for column in columns] for row in a]
//!
//! where `value` is a function, sum(...) or a piece of code, for example
//!
//!     s = 0.0
//!     for x, y in zip(row, column): s += x * y * 0.5              (or a sum with a correction, the largest difference, two sums and their quotient ...)
//!     return s
//!
//! One such value, the sum of the products, has a kernel (`sum_of_products`, dots.rs). Otherwise this file asks nothing about what is calculated. It looks for what
//! makes the values independent of one another: the code only sets variables of its own, each of them before it is read, and nothing in it raises an error,
//! stores something or calls a function that is not known. Then SIDE columns run side by side, as in apart.rs: every variable that lives longer than one round
//! becomes an array, and the C compiler makes vectors of the short loops. Each value gets its own operations in their order, so the bits stay the same.
//!
//! The elements that SIDE columns have in a round are copied so that they lie next to each other, for ROUNDS rounds, and all rows use the copy: that is
//! what makes the difference to doing it row by row.
use super::abreast::flat;
use super::depend::open_reads;
use super::stmts::{deep, each_expr};
use super::*;
use crate::ast::BinOp;

/// Columns side by side, and rounds for which their elements are copied: both together stay in the second cache.
const SIDE: usize = 32;
const ROUNDS: usize = 256;
/// So many rounds go together, to load and store the arrays once
const TURNS: usize = 4;

#[derive(Clone, Copy, PartialEq)]
pub(super) enum From { Row, Column }
/// What is calculated for a row and a column
pub(super) struct Value<'a> {
    pub inst: Option<InstId>,
    /// The other parameters of the function and their values, which are the same for all
    pub others: Vec<(LocalId, &'a TE)>,
    pub head: Vec<&'a TS>,
    pub inner: Vec<&'a TS>,
    pub tail: Vec<&'a TS>,
    pub result: &'a TE,
    /// Variables of the loop that are an element of the row or of the column
    pub elements: Vec<(LocalId, From)>,
    /// The counter of a loop over places, and `row[k]`, `column[k]` in it
    pub counter: Option<LocalId>,
    pub places: Vec<(*const TE, From)>,
    /// 0: to the end of the shorter list, 1 and 2: to the end of the row or of the column, which the other one has to reach
    pub reach: u32,
    pub sets: HashSet<LocalId>,
    /// Variables around it that it reads
    pub around: HashSet<LocalId>,
}

impl Gen<'_> {
    /// Is `item` such a value for the list in the variable `column`? Also the expression for the row.
    pub(super) fn table_value<'a>(&self, item: &'a TE, column: LocalId) -> Option<(Value<'a>, &'a TE)> {
        // (a function is not changed while code is written)
        let (inst, stmts, result, params, args): (_, &'a [TS], &'a TE, Vec<LocalId>, &'a [TE]) = match &item.k {
            TX::Call(f, args) => {
                let x = &self.c.insts[*f as usize];
                if *f == self.f.inst || x.is_gen || x.item.is_some() || x.self_ty.is_some() || x.params.len() != args.len() || x.body.params.len() != args.len() || x.body.locals.iter().any(|l| l.store != Store::Plain || l.flag) { return None; }
                // SAFETY: the bodies stay where they are until all code is written
                let b: &'a [TS] = unsafe { &*(&x.body.stmts[..] as *const [TS]) };
                let [first @ .., TS { k: SX::Return(Some(r)), .. }] = b else { return None };
                (Some(*f), first, r, x.body.params.clone(), args)
            }
            TX::Block(b, r) => (None, b, r, vec![], &[]),
            _ => return None,
        };
        let is_column = |e: &TE| matches!(e.k, TX::Local(l) if l == column);
        // which parameter is which list
        let (mut row, mut roles, mut others): (Option<&'a TE>, HashMap<LocalId, From>, Vec<(LocalId, &'a TE)>) = Default::default();
        if inst.is_none() { roles.insert(column, From::Column); }
        for (p, a) in params.iter().zip(args) {
            if is_column(a) { roles.insert(*p, From::Column); }
            else if matches!(self.c.t.k(a.ty), TyK::List(_)) {
                if row.is_some_and(|r| self.nest_key(r).is_none() || self.nest_key(r) != self.nest_key(a)) { return None; }
                row = Some(a);
                roles.insert(*p, From::Row);
            } else { others.push((*p, a)); }
        }
        let mut all = vec![];
        flat(stmts, &mut all);
        let at = all.iter().position(|s| matches!(s.k, SX::For(..)))?;
        let SX::For(srcs, body, els) = &all[at].k else { return None };
        let mut inner = vec![];
        flat(body, &mut inner);
        let mut v = Value { inst, others, head: all[..at].to_vec(), inner, tail: all[at + 1..].to_vec(), result, elements: vec![], counter: None, places: vec![], reach: 0, sets: HashSet::new(), around: HashSet::new() };
        // straight on, apart from conditions
        let mut plain = els.is_empty() && !v.inner.is_empty();
        for s in v.head.iter().chain(&v.inner).chain(&v.tail) {
            deep(std::slice::from_ref(*s), &mut |e| plain &= !matches!(e.k, TX::Block(..) | TX::Walrus(..) | TX::WalrusGlobal(..) | TX::Global { .. } | TX::Field(..)), &mut |_| {});
            deep(std::slice::from_ref(*s), &mut |_| {}, &mut |s| match &s.k {
                SX::Set(p, _) | SX::Aug(p, ..) => if let TX::Local(l) = p.k { v.sets.insert(l); } else { plain = false },
                SX::If(..) | SX::Block(_) => {}
                _ => plain = false,
            });
        }
        each_expr(result, &mut |e| plain &= !matches!(e.k, TX::Block(..) | TX::Walrus(..) | TX::Global { .. } | TX::Field(..)));
        if !plain { return None; }
        // the lists that the loop goes through
        let mut side = |e: &'a TE| -> Option<From> {
            if let TX::Local(l) = e.k { if let Some(f) = roles.get(&l) { return Some(*f); } }
            // without a function the row is any other list
            if inst.is_some() || row.is_some_and(|r| self.nest_key(r).is_none() || self.nest_key(r) != self.nest_key(e)) { return None; }
            row = Some(e);
            Some(From::Row)
        };
        match &srcs[..] {
            [LoopSrc { kind: Src::Range, e, vars }] => {
                let ([k], TX::Int(0), TX::Op("len", of), TX::Int(1)) = (&vars[..], &e[0].k, &e[1].k, &e[2].k) else { return None };
                v.reach = match side(&of[0])? { From::Row => 1, From::Column => 2 };
                v.counter = Some(*k).filter(|k| *k != u32::MAX);
                v.counter?;
                for s in &v.inner {
                    let mut found: Vec<&'a TE> = vec![];
                    // SAFETY: parts of the statements, which live as long as `item`
                    deep(std::slice::from_ref(*s), &mut |e| if let TX::Index(_, i) = &e.k { if matches!(i.k, TX::Local(l) if l == *k) { found.push(unsafe { &*(e as *const TE) }); } }, &mut |_| {});
                    for e in found { let TX::Index(l, _) = &e.k else { unreachable!("an index") }; if matches!(self.c.t.k(l.ty), TyK::List(_)) { let f = side(l)?; v.places.push((e, f)); } }
                }
            }
            _ => for s in srcs {
                let (Src::List, [x]) = (s.kind, &s.vars[..]) else { return None };
                let f = side(&s.e[0])?;
                if *x != u32::MAX { v.elements.push((*x, f)); }
                if srcs.len() == 1 { v.reach = if f == From::Row { 1 } else { 2 }; }
            },
        }
        let row = row?;
        let places: HashSet<*const TE> = v.places.iter().map(|p| p.0).collect();
        // the lists themselves are used for nothing else, and all other variables are the item's own, or the same for all
        let own: HashSet<LocalId> = v.sets.iter().copied().chain(v.elements.iter().map(|e| e.0)).chain(v.counter).collect();
        if own.len() != v.sets.len() + v.elements.len() + v.counter.is_some() as usize || own.contains(&column) || v.others.iter().any(|o| own.contains(&o.0)) { return None; }
        let (mut ok, mut around) = (true, HashSet::new());
        let mut look = |e: &TE| {
            fn go(e: &TE, places: &HashSet<*const TE>, f: &mut dyn FnMut(&TE)) {
                if places.contains(&(e as *const TE)) { return; }
                f(e);
                stmts::walk_expr(e, &mut |x| go(x, places, f), &mut |_| {});
            }
            go(e, &places, &mut |x| match &x.k {
                TX::Local(l) => {
                    ok &= matches!(self.c.t.k(x.ty), TyK::F64 | TyK::F32 | TyK::Int(_) | TyK::Bool);
                    if !own.contains(l) && !v.others.iter().any(|o| o.0 == *l) { ok &= inst.is_none(); around.insert(*l); }
                }
                TX::Index(..) | TX::Call(..) | TX::CallVirt(..) | TX::CallFn(..) | TX::CallItem(..) | TX::CallExtern(..) | TX::Spawn(_) => ok = false,
                _ => {}
            });
        };
        for s in v.head.iter().chain(&v.inner).chain(&v.tail) { stmts::walk(s, &mut look, &mut |_| {}); under(s, &mut look); }
        look(result);
        if !ok { return None; }
        // every variable is set before it is read; the loop may have no round at all
        let (mut sure, mut open) = (HashSet::new(), HashSet::new());
        open_reads(&v.head, &v.sets, &mut sure, false, &mut open);
        let mut in_loop = sure.clone();
        open_reads(&v.inner, &v.sets, &mut in_loop, false, &mut open);
        open_reads(&v.tail, &v.sets, &mut sure, false, &mut open);
        each_expr(result, &mut |e| if let TX::Local(l) = e.k { if own.contains(&l) && !sure.contains(&l) { open.insert(l); } });
        // the element or the place of the last round is not there behind the loop
        let mut late = false;
        let loops: HashSet<LocalId> = v.elements.iter().map(|e| e.0).chain(v.counter).collect();
        for s in v.head.iter().chain(&v.tail) { deep(std::slice::from_ref(*s), &mut |e| late |= matches!(e.k, TX::Local(l) if loops.contains(&l)), &mut |_| {}); }
        for (_, e) in &v.others { each_expr(e, &mut |x| if let TX::Local(l) = x.k { around.insert(l); }); }
        v.around = around;
        (open.is_empty() && !late).then_some((v, row))
    }

    /// Is the value `first + x0 * y0 + x1 * y1 + ...`, whatever the statements look like? They are carried out with names instead of numbers.
    pub(super) fn sum_of_products(&self, v: &Value) -> Option<f64> {
        #[derive(Clone, Copy, PartialEq)]
        enum Is { Element(From), Sum, Product, Next, Other }
        let (TX::Local(sum), true) = (&v.result.k, v.tail.is_empty() && self.c.t.is_float(v.result.ty)) else { return None };
        let mut first = None;
        for s in &v.head { if let SX::Set(TE { k: TX::Local(l), .. }, e) = &s.k { if l == sum { first = if let TX::Float(x) = e.k { Some(x) } else { None }; } } else { return None } }
        let mut env: HashMap<LocalId, Is> = v.elements.iter().map(|e| (e.0, Is::Element(e.1))).collect();
        env.insert(*sum, Is::Sum);
        let is = |e: &TE, env: &HashMap<LocalId, Is>| -> Is {
            fn go(e: &TE, v: &Value, env: &HashMap<LocalId, Is>) -> Is {
                if let Some(p) = v.places.iter().find(|p| p.0 == e as *const TE) { return Is::Element(p.1); }
                match &e.k {
                    TX::Local(l) => env.get(l).copied().unwrap_or(Is::Other),
                    TX::Bin(BinOp::Mul, a, b) => match (go(a, v, env), go(b, v, env)) { (Is::Element(a), Is::Element(b)) if a != b => Is::Product, _ => Is::Other },
                    TX::Bin(BinOp::Add, a, b) => match (go(a, v, env), go(b, v, env)) { (Is::Sum, Is::Product) | (Is::Product, Is::Sum) => Is::Next, _ => Is::Other },
                    _ => Is::Other,
                }
            }
            if self.c.t.sh(e.ty) == self.c.t.sh(v.result.ty) { go(e, v, env) } else { Is::Other }
        };
        for s in &v.inner {
            let (l, x) = match &s.k {
                SX::Set(TE { k: TX::Local(l), .. }, e) => (*l, is(e, &env)),
                SX::Aug(TE { k: TX::Local(l), .. }, BinOp::Add, e) => (*l, match (env.get(l), is(e, &env)) { (Some(Is::Sum), Is::Product) | (Some(Is::Product), Is::Sum) => Is::Next, _ => Is::Other }),
                _ => return None,
            };
            env.insert(l, x);
        }
        (env.get(sum) == Some(&Is::Next)).then_some(first?)
    }

    /// The C code for all values: `a` is the C array of the rows with `rows` of them, `y` the one of the `cols` columns, `inner` the number of rounds, and
    /// `to(r)` the address of the values for row r. None when something in the code may raise.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn write_table(&mut self, v: &Value, float: &str, a: &str, rows: &str, y: &str, cols: &str, inner: &str, to: &dyn Fn(&str) -> String) -> Option<String> {
        let id = self.id();
        let mut o = String::from("{\n");
        // what is the same for all is calculated in front, by the function that calls
        let mut names = HashMap::new();
        for (p, e) in &v.others {
            let (ct, x) = (self.cty(e.ty), self.ex(e));
            if !self.lane_text(&x) || !matches!(self.k(e.ty), TyK::F64 | TyK::F32 | TyK::Int(_) | TyK::Bool) { return None; }
            writeln!(o, "const {ct} o{id}_{p} = {x};").unwrap();
            names.insert(*p, format!("o{id}_{p}"));
        }
        let outer = v.inst.map(|i| {
            let locals = self.c.insts[i as usize].body.locals.clone();
            let facts = self.facts_of(i);
            std::mem::replace(&mut self.f, Fun { inst: i, locals, names, facts, ..Fun::default() })
        });
        let was = (std::mem::replace(&mut self.f.lane, true), std::mem::take(&mut self.f.ready));
        let text = self.table_text(v, float, id, a, rows, y, cols, inner, to);
        (self.f.lane, self.f.ready) = was;
        if let Some(f) = outer { self.f = f; }
        o.push_str(&text?);
        o.push_str("}\n");
        Some(o)
    }
    #[allow(clippy::too_many_arguments)]
    fn table_text(&mut self, v: &Value, float: &str, id: u32, a: &str, rows: &str, y: &str, cols: &str, inner: &str, to: &dyn Fn(&str) -> String) -> Option<String> {
        for (p, f) in &v.places { self.f.ready.insert(*p, if *f == From::Row { "x_".into() } else { "y_".into() }); }
        // variables that go from one round to the next, or are read behind the loop
        let (mut kept, mut sure) = (HashSet::new(), HashSet::new());
        open_reads(&v.inner, &v.sets, &mut sure, false, &mut kept);
        // set under a condition only: otherwise it keeps the value from before
        kept.extend(v.sets.iter().filter(|l| { let mut hit = false; v.inner.iter().for_each(|s| ranges::assigned(std::slice::from_ref(*s), &mut |x| hit |= x == **l)); hit && !sure.contains(l) }));
        let mut behind = HashSet::new();
        open_reads(&v.tail, &v.sets, &mut HashSet::new(), false, &mut behind);
        each_expr(v.result, &mut |e| if let TX::Local(l) = e.k { if v.sets.contains(&l) { behind.insert(l); } });
        kept.extend(behind);
        let mut kept: Vec<LocalId> = kept.into_iter().collect();
        kept.sort();
        let mut sets: Vec<LocalId> = v.sets.iter().copied().collect();
        sets.sort();
        let ct = |g: &mut Self, l: LocalId| { let t = g.f.locals[l as usize].ty; g.cty(t) };
        let mut declare = String::new();
        for l in &sets {
            if !matches!(self.k(self.f.locals[*l as usize].ty), TyK::F64 | TyK::F32 | TyK::Int(_) | TyK::Bool) { return None; }
            writeln!(declare, "{} v{l};", ct(self, *l)).unwrap();
        }
        let load: String = kept.iter().map(|l| format!("v{l} = s{id}_{l}[l_];\n")).collect();
        let store: String = kept.iter().map(|l| format!("s{id}_{l}[l_] = v{l};\n")).collect();
        let (mut head, mut one, mut tail) = (String::new(), String::new(), String::new());
        for s in &v.head { self.stmt(&mut head, s); }
        for (x, f) in &v.elements { writeln!(one, "const {} v{x} = {};", ct(self, *x), if *f == From::Row { "x_" } else { "y_" }).unwrap(); }
        for s in &v.inner { self.stmt(&mut one, s); }
        for s in &v.tail { self.stmt(&mut tail, s); }
        let result = self.ex(v.result);
        writeln!(tail, "t_[l_] = {result};").unwrap();
        if [&head, &one, &tail].iter().any(|t| !self.lane_text(t) || t.contains("bad_")) { return None; }
        // a variable that the head does not set, and that only some rounds would, has no value to load
        let first: String = kept.iter().map(|l| format!("v{l} = 0;\n")).collect();
        let place = |q: usize| if let Some(k) = v.counter { format!("const i64 v{k} = k_ + {q}; (void)v{k};\n") } else { String::new() };
        let round = |n: usize| -> String { (0..n).map(|q| format!("{{ const {float} x_ = r_[k_ - f_ + {q}], y_ = p_[(k_ - f_ + {q}) * {SIDE} + l_]; (void)x_; (void)y_;\n{}{one}}}\n", place(q))).collect() };
        let lanes = |body: String| format!("for (int l_ = 0; l_ < {SIDE}; l_++) {{\n{declare}{body}}}\n");
        let block = format!("if (f_ == 0) {}else {{ {} }}\ni64 k_ = f_;\nfor (; k_ + {TURNS} <= g_; k_ += {TURNS}) {}for (; k_ < g_; k_++) {}if (g_ == n_) {}else {{ {} }}\n",
            lanes(format!("{first}{head}{store}")),
            kept.iter().enumerate().map(|(i, l)| format!("memcpy(s{id}_{l}, h_ + (r0_ * {} + {i}) * {}, sizeof s{id}_{l});", kept.len(), 8 * SIDE)).collect::<Vec<_>>().join(" "),
            lanes(format!("{load}{}{store}", round(TURNS))), lanes(format!("{load}{}{store}", round(1))), lanes(format!("{load}{tail}")),
            kept.iter().enumerate().map(|(i, l)| format!("memcpy(h_ + (r0_ * {} + {i}) * {}, s{id}_{l}, sizeof s{id}_{l});", kept.len(), 8 * SIDE)).collect::<Vec<_>>().join(" "));
        let mut o = String::new();
        writeln!(o, "const i64 n_ = {inner}, w_ = {cols}, q_ = {rows};\n{float}* const p_ = __builtin_malloc((size_t)({ROUNDS} * {SIDE}) * sizeof({float}));\nchar* const h_ = n_ > {ROUNDS} ? __builtin_malloc((size_t)q_ * {}) : NULL;", (kept.len() * 8 * SIDE).max(1)).unwrap();
        writeln!(o, "if (!p_ || (n_ > {ROUNDS} && !h_)) cy_raise(CY_E_MEMORY, NULL, \"out of memory\");").unwrap();
        writeln!(o, "for (i64 c_ = 0; c_ < w_; c_ += {SIDE}) for (i64 f_ = 0; f_ < n_; f_ += {ROUNDS}) {{\nconst int m_ = (int)(w_ - c_ < {SIDE} ? w_ - c_ : {SIDE}); const i64 g_ = n_ - f_ < {ROUNDS} ? n_ : f_ + {ROUNDS};").unwrap();
        writeln!(o, "bg_side_{float}(p_, {y} + c_, m_, f_, g_ - f_);\nfor (i64 r0_ = 0; r0_ < q_; r0_++) {{\nconst {float}* const r_ = (const {float}*)((const BgAnyList*){a}[r0_])->data + f_; {float}* const t_ = (g_ == n_) ? {} + c_ : NULL; (void)r_; (void)t_;", to("r0_")).unwrap();
        for l in &kept { let c = ct(self, *l); writeln!(o, "{c} s{id}_{l}[{SIDE}];").unwrap(); }
        // full blocks have a length that the C compiler knows
        writeln!(o, "if (m_ == {SIDE}) {{\n{block}}} else {{\n{}}}\n}}\n}}\n__builtin_free(p_); __builtin_free(h_);", block.replace(&format!("l_ < {SIDE};"), "l_ < m_;")).unwrap();
        Some(o)
    }
}
/// `f` for the expressions of the statements inside of `s`
fn under(s: &TS, f: &mut dyn FnMut(&TE)) {
    let mut inner: Vec<*const [TS]> = vec![];
    stmts::walk(s, &mut |_| {}, &mut |b| inner.push(b));
    // SAFETY: parts of `s`
    for b in inner { for s in unsafe { &*b } { stmts::walk(s, f, &mut |_| {}); under(s, f); } }
}
