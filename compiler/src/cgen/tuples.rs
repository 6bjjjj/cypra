//! `x, y = a, b` goes through a hidden variable that holds the tuple. When all that happens to a tuple variable is that tuples written out are
//! assigned to it and that its parts are read, each part becomes a variable of its own. For gcc that makes no difference, but the passes that
//! prove things about numbers and lists follow variables: `v, i = px[o + x], at + 4 * x` is then as good as two assignments.
use super::*;
use crate::check::constants::{each_block, each_stmt};

impl Gen<'_> {
    pub fn split_tuples(&mut self) {
        for i in 0..self.c.insts.len() {
            let mut b = std::mem::take(&mut self.c.insts[i].body);
            let parts = self.whole_tuples(&b);
            if !parts.is_empty() {
                self.split_body(&mut b, parts);
            }
            self.c.insts[i].body = b;
        }
    }

    /// The tuple variables that can be taken apart, with the types of their parts
    fn whole_tuples(&self, b: &Body) -> HashMap<LocalId, Vec<Ty>> {
        let mut out: HashMap<LocalId, Vec<Ty>> = HashMap::new();
        for (l, x) in b.locals.iter().enumerate() {
            if let (TyK::Tuple(v), Store::Plain, false) = (self.c.t.k(x.ty), &x.store, x.flag) {
                if !v.iter().any(|t| matches!(self.c.t.k(*t), TyK::Unit | TyK::Never)) {
                    out.insert(l as LocalId, v.clone());
                }
            }
        }
        b.params.iter().for_each(|p| { out.remove(p); });
        if out.is_empty() {
            return out;
        }
        // every mention has to be one of the two kinds
        let count = std::cell::RefCell::new(HashMap::<LocalId, i64>::new());
        let add = |l: LocalId, n: i64| *count.borrow_mut().entry(l).or_default() += n;
        stmts::deep(&b.stmts, &mut |e| match &e.k {
            TX::Local(l) => add(*l, 1),
            TX::Walrus(l, _) => add(*l, 1),
            TX::TupleGet(t, _) => if let TX::Local(l) = t.k { add(l, -1) },
            _ => {}
        }, &mut |s| match &s.k {
            SX::Set(TE { k: TX::Local(l), .. }, TE { k: TX::Tuple(v), .. }) if out.get(l).is_some_and(|t| t.len() == v.len()) => add(*l, -1),
            SX::For(srcs, ..) => srcs.iter().flat_map(|s| &s.vars).for_each(|l| add(*l, 1)),
            SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(|l| add(l, 1)),
            // the variables of a parallel loop are declared by their numbers
            SX::ParFor { body, .. } => stmts::deep(body, &mut |e| if let TX::Local(l) = e.k { add(l, 1) }, &mut |_| {}),
            _ => {}
        });
        out.retain(|l, _| count.borrow().get(l) == Some(&0));
        out
    }

    fn split_body(&self, b: &mut Body, parts: HashMap<LocalId, Vec<Ty>>) {
        let tries = stmts::has_try(&b.stmts);
        let mut first: HashMap<LocalId, LocalId> = HashMap::new();
        let mut names: Vec<(&LocalId, &Vec<Ty>)> = parts.iter().collect();
        names.sort();
        let new = |b: &mut Body, l: LocalId, v: &[Ty], tag: &str| {
            let at = b.locals.len() as LocalId;
            for (k, t) in v.iter().enumerate() {
                let x = Local { name: format!("{}{tag}{k}", b.locals[l as usize].name), ty: *t, bits: 64, nonneg: false, ..b.locals[l as usize].clone() };
                b.locals.push(x);
            }
            at
        };
        for (l, v) in names {
            first.insert(*l, new(b, *l, v, "."));
        }
        // the parts first: values may read them
        each_block(&mut b.stmts, &mut |e| if let TX::TupleGet(t, k) = &e.k {
            if let Some(f) = matches!(t.k, TX::Local(_)).then(|| if let TX::Local(l) = t.k { first.get(&l) } else { None }).flatten() {
                e.k = TX::Local(f + k);
            }
        });
        let mut stmts = std::mem::take(&mut b.stmts);
        let mut held: HashMap<LocalId, LocalId> = HashMap::new();
        each_stmt(&mut stmts, &mut |s| {
            let SX::Set(TE { k: TX::Local(l), .. }, TE { k: TX::Tuple(v), .. }) = &mut s.k else { return };
            let Some(f) = first.get(l).copied() else { return };
            let own = f..f + v.len() as LocalId;
            // All values are computed before the first part changes. That only shows when a value reads a part, or when one raises an error that
            // is caught here.
            let mut reads = tries;
            v.iter().for_each(|x| stmts::each_expr(x, &mut |e| reads |= matches!(e.k, TX::Local(m) if own.contains(&m))));
            let to = |l: LocalId, x: &TE| TE { k: TX::Local(l), ty: x.ty, sp: x.sp };
            let mut out = vec![];
            let at = if reads && v.len() > 1 { *held.entry(*l).or_insert_with(|| new(b, *l, &parts[l], "'")) } else { f };
            let targets: Vec<TE> = v.iter().enumerate().map(|(k, x)| to(at + k as LocalId, x)).collect();
            for (t, x) in targets.iter().zip(std::mem::take(v)) {
                out.push(TS { sp: s.sp, k: SX::Set(t.clone(), x) });
            }
            if at != f {
                out.extend(targets.into_iter().enumerate().map(|(k, t)| TS { sp: s.sp, k: SX::Set(to(f + k as LocalId, &t), t) }));
            }
            s.k = SX::Block(out);
        });
        b.stmts = stmts;
    }
}
