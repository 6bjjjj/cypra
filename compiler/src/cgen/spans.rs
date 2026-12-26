//! `nums = range(n)`: a range is a list in Cypra. When nothing happens to the variable but that loops go over it and that its length is asked for,
//! no list is made: the ends are kept, and every loop counts by itself.
use super::*;
use crate::ast::BinOp;
use crate::check::constants::{each_block, each_stmt};

impl Gen<'_> {
    pub fn keep_ranges(&mut self) {
        if self.opt.trace {
            return;
        }
        for i in 0..self.c.insts.len() {
            let mut b = std::mem::take(&mut self.c.insts[i].body);
            let found = self.ranges_in(&b);
            if !found.is_empty() {
                self.count_instead(&mut b, found);
            }
            self.c.insts[i].body = b;
        }
    }

    /// The variables that are such ranges, with their steps
    fn ranges_in(&self, b: &Body) -> Vec<(LocalId, i128)> {
        let mut out: Vec<(LocalId, i128)> = vec![];
        let (mut sets, count) = (HashMap::<LocalId, u32>::new(), std::cell::RefCell::new(HashMap::<LocalId, i64>::new()));
        let add = |l: LocalId, n: i64| *count.borrow_mut().entry(l).or_default() += n;
        stmts::deep(&b.stmts, &mut |e| match &e.k {
            TX::Local(l) => add(*l, 1),
            TX::Walrus(l, _) => add(*l, 1),
            TX::Op("len", v) => if let TX::Local(l) = v[0].k { add(l, -1) },
            _ => {}
        }, &mut |s| match &s.k {
            SX::Set(TE { k: TX::Local(l), .. }, v) => {
                if let Some((_, k)) = written_range(v) {
                    out.push((*l, k));
                    add(*l, -1);
                }
                *sets.entry(*l).or_default() += 1;
            }
            SX::For(srcs, ..) => for x in srcs {
                x.vars.iter().for_each(|l| add(*l, 1));
                if let (Src::List, TX::Local(l)) = (x.kind, &x.e[0].k) {
                    add(*l, -1);
                }
            },
            SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(|l| add(l, 1)),
            SX::ParFor { captures, .. } => captures.iter().for_each(|l| add(*l, 1)),
            _ => {}
        });
        let count = count.into_inner();
        out.retain(|(l, _)| {
            let x = &b.locals[*l as usize];
            x.store == Store::Plain && !x.flag && !b.params.contains(l) && sets.get(l) == Some(&1) && count.get(l) == Some(&0)
        });
        out
    }

    fn count_instead(&self, b: &mut Body, found: Vec<(LocalId, i128)>) {
        let int = INT;
        let mut ends: HashMap<LocalId, (LocalId, LocalId, i128)> = HashMap::new();
        for (l, step) in found {
            let at = b.locals.len() as LocalId;
            for tag in ["first", "end"] {
                let x = &b.locals[l as usize];
                let new = Local { name: format!("{}.{tag}", x.name), ty: int, ..x.clone() };
                b.locals.push(new);
            }
            ends.insert(l, (at, at + 1, step));
        }
        let var = |l: LocalId, sp: Span| TE { k: TX::Local(l), ty: int, sp };
        let num = |v: i128, sp: Span| TE { k: TX::Int(v), ty: int, sp };
        let source = |l: LocalId, sp: Span, vars: Vec<LocalId>| {
            let (a, z, step) = ends[&l];
            LoopSrc { kind: Src::Range, e: vec![var(a, sp), var(z, sp), num(step, sp)], vars }
        };
        each_stmt(&mut b.stmts, &mut |s| match &mut s.k {
            SX::Set(TE { k: TX::Local(l), .. }, v) if ends.contains_key(l) => {
                let (l, sp) = (*l, v.sp);
                let (e, _) = written_range(v).expect("a range");
                let at = e[0].sp;
                let (a, z) = (e[0].clone(), e[1].clone());
                let (first, end, _) = ends[&l];
                let near = |e: &TE| exprs::const_val(e).is_some_and(|v| v.abs() < 1 << 60);
                let known = near(&a) && near(&z);
                let mut b = vec![TS { sp, k: SX::Set(var(first, at), a) }, TS { sp, k: SX::Set(var(end, at), z) }];
                if !known {
                    // an empty loop tests the ends, in the place where the list would have been made
                    b.push(TS { sp, k: SX::For(vec![source(l, at, vec![])], vec![], vec![]) });
                }
                s.k = SX::Block(b);
            }
            SX::For(srcs, ..) => for x in srcs {
                if let (Src::List, TX::Local(l)) = (x.kind, &x.e[0].k) {
                    if ends.contains_key(l) {
                        *x = source(*l, x.e[0].sp, std::mem::take(&mut x.vars));
                    }
                }
            },
            _ => {}
        });
        each_block(&mut b.stmts, &mut |e| {
            let TX::Op("len", v) = &e.k else { return };
            let TX::Local(l) = v[0].k else { return };
            if let Some((a, z, step)) = ends.get(&l).copied() {
                // max((end - first + step - 1) // step, 0)
                let (sp, bin) = (e.sp, |op, a, b| TE { k: TX::Bin(op, Box::new(a), Box::new(b)), ty: int, sp: e.sp });
                let n = bin(BinOp::Sub, var(z, sp), var(a, sp));
                let n = if step == 1 { n } else { bin(BinOp::FloorDiv, bin(BinOp::Add, n, num(step - 1, sp)), num(step, sp)) };
                e.k = TX::Op("max2", vec![n, num(0, sp)]);
            }
        });
    }
}

/// `[k for k in range(a, b, step)]` with a constant step above 0, as the checker writes `range(a, b, step)` where a list is wanted: a, b and step
fn written_range(v: &TE) -> Option<(&[TE], i128)> {
    let TX::Block(b, r) = &v.k else { return None };
    let ([TS { k: SX::Set(TE { k: TX::Local(l), .. }, TE { k: TX::List(none), .. }), .. }, TS { k: SX::For(srcs, body, other), .. }], TX::Local(m)) = (&b[..], &r.k) else { return None };
    let ([s], [TS { k: SX::Expr(TE { k: TX::Op("list.append", a), .. }), .. }]) = (&srcs[..], &body[..]) else { return None };
    let (Src::Range, [k], [first, end, TE { k: TX::Int(step), .. }]) = (s.kind, &s.vars[..], &s.e[..]) else { return None };
    let is = |e: &TE, l: LocalId| matches!(e.k, TX::Local(x) if x == l);
    // the ends must not depend on the variables that go away
    let mut own = false;
    [first, end].into_iter().for_each(|e| stmts::each_expr(e, &mut |x| own |= is(x, *k) || is(x, *l) || matches!(x.k, TX::Walrus(..))));
    (none.is_empty() && other.is_empty() && l == m && is(&a[0], *l) && is(&a[1], *k) && (1..=1 << 40).contains(step) && !own).then_some((&s.e[..], *step))
}
