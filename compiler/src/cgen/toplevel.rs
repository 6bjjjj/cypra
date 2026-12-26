//! Variables of a module that only the code at its top level uses become local variables of the function that runs this code. So the loops
//! of a script without functions are compiled like loops in functions: nest.rs, rows.rs and blocks.rs follow local variables.
use super::*;
use crate::check::constants::{each_block, each_stmt, each_target};

impl Gen<'_> {
    pub fn module_locals(&mut self) {
        if std::env::var("CYPRA_LISTS").is_ok_and(|v| v == "off") {
            return;
        }
        // which function uses a variable, None: several, or in a way that has to be tested when the program runs
        let mut user: HashMap<u32, Option<InstId>> = HashMap::new();
        for i in 0..self.c.insts.len() {
            let mut b = std::mem::take(&mut self.c.insts[i].body.stmts);
            let mut seen = |g: u32, plain: bool| {
                let u = user.entry(g).or_insert(Some(i as InstId));
                if *u != Some(i as InstId) || !plain {
                    *u = None;
                }
            };
            each_block(&mut b, &mut |e| if let TX::Global { id, checked } = e.k { seen(id, !checked) });
            each_target(&mut b, &mut |e| if let TX::Global { id, .. } | TX::WalrusGlobal(id, _) = e.k { seen(id, true) });
            self.c.insts[i].body.stmts = b;
        }
        for i in self.c.inits.clone() {
            let mut b = std::mem::take(&mut self.c.insts[i as usize].body);
            let mut parallel = false;
            each_stmt(&mut b.stmts, &mut |s| parallel |= matches!(s.k, SX::ParFor { .. }));
            if !parallel {
                self.move_globals(i, &mut b, &user);
            }
            self.c.insts[i as usize].body = b;
        }
    }

    fn move_globals(&mut self, i: InstId, b: &mut Body, user: &HashMap<u32, Option<InstId>>) {
        let module = self.c.insts[i as usize].module;
        let mut moved: HashMap<u32, LocalId> = HashMap::new();
        for g in 0..self.c.globals.len() {
            let x = &self.c.globals[g];
            let own = x.module == module && !x.used_in_fn && !x.needs_flag && user.get(&(g as u32)) == Some(&Some(i));
            if !own || self.c.t.open_var(x.ty).is_some() || matches!(self.k(x.ty), TyK::Unit | TyK::Never) {
                continue;
            }
            moved.insert(g as u32, b.locals.len() as LocalId);
            b.locals.push(Local { name: x.name.clone(), ty: x.ty, store: Store::Plain, sp: x.span, bits: 64, nonneg: false, writes: 0, flag: false });
            // it is not declared; its type stays, because a class that is only named somewhere may still be checked, and its methods may use it
            self.moved.insert(g as u32);
        }
        if moved.is_empty() {
            return;
        }
        let mut change = |e: &mut TE| match &mut e.k {
            TX::Global { id, .. } => {
                if let Some(l) = moved.get(id) {
                    e.k = TX::Local(*l);
                }
            }
            TX::WalrusGlobal(id, v) => {
                if let Some(l) = moved.get(id) {
                    let v = std::mem::replace(&mut **v, TE { k: TX::None, ty: UNIT, sp: e.sp });
                    e.k = TX::Walrus(*l, Box::new(v));
                }
            }
            _ => {}
        };
        each_target(&mut b.stmts, &mut change);
        each_block(&mut b.stmts, &mut change);
        self.name_loops(b, &moved.into_values().collect());
    }

    /// `for hidden in xs: x = hidden; ...` becomes `for x in xs: ...`
    fn name_loops(&mut self, b: &mut Body, moved: &HashSet<LocalId>) {
        let mut uses: HashMap<LocalId, u32> = HashMap::new();
        each_block(&mut b.stmts, &mut |e| if let TX::Local(l) | TX::Walrus(l, _) = e.k { *uses.entry(l).or_default() += 1 });
        each_stmt(&mut b.stmts, &mut |s| match &s.k {
            SX::For(srcs, ..) => srcs.iter().flat_map(|s| &s.vars).for_each(|v| *uses.entry(*v).or_default() += 1),
            SX::Try { handlers, .. } => handlers.iter().filter_map(|h| h.var).for_each(|v| *uses.entry(v).or_default() += 1),
            _ => {}
        });
        let locals = &b.locals;
        let t = &self.c.t;
        each_stmt(&mut b.stmts, &mut |s| {
            let SX::For(srcs, body, _) = &mut s.k else { return };
            while let Some(TS { k: SX::Set(TE { k: TX::Local(x), .. }, TE { k: TX::Local(hidden), .. }), .. }) = body.first() {
                let (x, hidden) = (*x, *hidden);
                let mut vars: Vec<&mut LocalId> = srcs.iter_mut().flat_map(|s| s.vars.iter_mut()).collect();
                // the variable of the loop is used for nothing else
                let same = t.sh(locals[x as usize].ty) == t.sh(locals[hidden as usize].ty) && locals[hidden as usize].store == Store::Plain;
                if !moved.contains(&x) || !same || uses.get(&hidden) != Some(&2) || vars.iter().any(|v| **v == x) {
                    break;
                }
                let Some(v) = vars.iter_mut().find(|v| ***v == hidden) else { break };
                **v = x;
                body.remove(0);
            }
        });
    }
}
