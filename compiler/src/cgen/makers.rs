//! Lists that other functions fill. `def legal_moves(self): out = []; self.moves(out, False); return out` is a *maker*: it makes a list, has it filled
//! and returns it. In `moves = pos.legal_moves()` its statements take the place of the call, so that the list belongs to the variable `moves` from
//! the start. When only the calling function knows it then (own.rs), it lives on the stack.
//!
//! How long such a list becomes nobody knows when the program is compiled, but the place where it is made can remember how long the last ones
//! were: the operation `list.made` behind the call that fills it takes note (bg_learn in gen.h), and the next list gets this room at once.
use super::exprs::te;
use super::*;
use crate::check::constants::{each_block, each_stmt};

/// Nodes of the largest maker, and of all copies of it in one function
const SMALL: usize = 32;
const ALL: usize = 160;

impl Gen<'_> {
    pub fn open_makers(&mut self) {
        if self.opt.trace || std::env::var("CYPRA_LISTS").is_ok_and(|v| v == "off") {
            return;
        }
        let makers: HashMap<InstId, (Body, usize)> = (0..self.c.insts.len() as InstId).filter_map(|i| Some((i, self.maker(i)?))).collect();
        // errors name the function in the program text
        let mut names: Vec<InstId> = makers.keys().copied().collect();
        names.sort();
        for i in names {
            stmts::deep(&makers[&i].0.stmts, &mut |e| {
                let v = self.origin.entry(e.sp).or_default();
                if !v.contains(&i) {
                    v.push(i);
                }
            }, &mut |_| {});
        }
        for i in 0..self.c.insts.len() {
            if self.c.insts[i].is_gen {
                continue;
            }
            let mut b = std::mem::take(&mut self.c.insts[i].body);
            // the variable gets its new list before the call that fills it: an exception that is caught in here would show that
            if !makers.is_empty() && !stmts::has_try(&b.stmts) {
                let mut calls: HashMap<InstId, usize> = HashMap::new();
                stmts::deep(&b.stmts, &mut |e| if let TX::Call(c, _) = &e.k { *calls.entry(*c).or_default() += 1 }, &mut |_| {});
                let (locals, first, mut more) = (&b.locals, b.locals.len(), vec![]);
                each_stmt(&mut b.stmts, &mut |s| {
                    let SX::Set(TE { k: TX::Local(l), ty, .. }, TE { k: TX::Call(c, args), .. }) = &mut s.k else { return };
                    let Some((f, nodes)) = makers.get(c).filter(|_| *c as usize != i) else { return };
                    let same = |a: Ty, b: Ty| self.c.t.sh(a) == self.c.t.sh(b);
                    let fits = f.params.len() == args.len() && f.params.iter().zip(&*args).all(|(p, a)| same(f.locals[*p as usize].ty, a.ty) && !has_walrus(a));
                    if fits && calls[c] * nodes <= ALL && locals.get(*l as usize).is_some_and(|x| x.store == Store::Plain && !x.flag && same(x.ty, *ty)) && same(*ty, self.c.insts[*c as usize].ret) {
                        s.k = SX::Block(open(f, *l, std::mem::take(args), first, &mut more));
                    }
                });
                b.locals.extend(more);
            }
            note_made(&mut b.stmts, &b.locals);
            self.c.insts[i].body = b;
        }
    }

    /// `out = []`, statements that set own variables or call something, at least one of them with `out`, and `return out`
    fn maker(&self, i: InstId) -> Option<(Body, usize)> {
        let x = &self.c.insts[i as usize];
        if x.is_gen || x.item.is_some() || x.raises || self.self_by_ptr(i) || x.def.has_decorator("noinline") || x.body.locals.iter().any(|l| l.store != Store::Plain || l.flag) {
            return None;
        }
        let [TS { k: SX::Set(TE { k: TX::Local(out), .. }, TE { k: TX::List(none), .. }), .. }, mid @ .., TS { k: SX::Return(Some(TE { k: TX::Local(back), ty, .. })), .. }] = &x.body.stmts[..] else { return None };
        if !none.is_empty() || out != back || x.body.params.contains(out) || self.c.t.sh(*ty) != self.c.t.sh(x.ret) || self.c.t.sh(*ty) != self.c.t.sh(x.body.locals[*out as usize].ty) {
            return None;
        }
        let (mut nodes, mut ok, mut filled) = (0, true, false);
        for s in mid {
            let e = match &s.k {
                SX::Expr(e) => e,
                SX::Set(TE { k: TX::Local(l), .. }, e) if l != out => e,
                _ => return None,
            };
            filled |= matches!(&s.k, SX::Expr(TE { k: TX::Call(_, v), .. }) if v.iter().any(|x| matches!(x.k, TX::Local(l) if l == *out)));
            stmts::each_expr(e, &mut |e| {
                nodes += 1;
                ok &= match &e.k {
                    TX::Call(c, _) => *c != i,
                    TX::Walrus(..) | TX::WalrusGlobal(..) | TX::Block(..) | TX::SelfItem | TX::EnvGet(..) | TX::MakeItem(..) | TX::ItemFn(..) | TX::ItemFnLater(..) | TX::Spawn(_) => false,
                    _ => true,
                };
            });
        }
        (ok && filled && nodes <= SMALL).then(|| (x.body.clone(), nodes))
    }

    /// Variables of a function whose lists are filled by others
    pub fn made_in(&self, b: &[TS]) -> HashSet<LocalId> {
        let r = std::cell::RefCell::new(HashSet::new());
        stmts::deep(b, &mut |e| if let TX::Op("list.made", v) = &e.k { if let TX::Local(l) = v[0].k { r.borrow_mut().insert(l); } }, &mut |_| {});
        r.into_inner()
    }
    /// Such a list gets as much room as the last ones needed: on the stack when only this function knows it.
    pub fn find_rooms(&mut self) {
        if self.f.gen || self.f.tries {
            return;
        }
        let mut v: Vec<LocalId> = self.f.made.iter().copied().filter(|l| self.f.own.contains_key(&(false, *l))).collect();
        v.sort();
        for l in v {
            // only numbers: lists of texts and objects gain nothing
            if matches!(self.k(self.f.locals[l as usize].ty), TyK::List(t) if self.has_ptrs(t)) {
                continue;
            }
            let k = self.id();
            self.f.rooms.insert(l, k);
            self.f.own.insert((false, l), own::LEARNED);
        }
    }
    /// `list.made`
    pub fn note_room(&mut self, v: &TE) -> String {
        match (&v.k, var_room(self, v)) {
            (TX::Local(l), Some(k)) => format!("{}(&room{k}, CY_LEN({}))", if self.f.own.contains_key(&(false, *l)) { "bg_learn_most" } else { "bg_learn" }, self.var(*l)),
            _ => "((void)0)".into(),
        }
    }
}
fn var_room(g: &Gen, v: &TE) -> Option<u32> {
    if let TX::Local(l) = v.k { g.f.rooms.get(&l).copied() } else { None }
}

/// The statements of maker `f` for `v = f(args)`. `first + more.len()` is the number of the next new variable of the calling function.
fn open(f: &Body, v: LocalId, args: Vec<TE>, first: usize, more: &mut Vec<Local>) -> Vec<TS> {
    let mut set = HashSet::new();
    ranges::assigned(&f.stmts, &mut |l| drop(set.insert(l)));
    let SX::Set(TE { k: TX::Local(out), .. }, _) = &f.stmts[0].k else { unreachable!("a maker") };
    let (mut names, mut b): (HashMap<LocalId, TX>, Vec<TS>) = (HashMap::from([(*out, TX::Local(v))]), vec![]);
    let mut new = |l: LocalId| {
        more.push(Local { name: format!("$of {}", f.locals[l as usize].name), ..f.locals[l as usize].clone() });
        (first + more.len() - 1) as LocalId
    };
    for (p, a) in f.params.iter().zip(args) {
        // a number, or a variable that nothing in here assigns to, takes the place of the parameter
        if !set.contains(p) && matches!(a.k, TX::Int(_) | TX::Bool(_) | TX::Float(_)) || matches!(a.k, TX::Local(l) if l != v && !set.contains(p) && (l as usize) < first) {
            names.insert(*p, a.k);
        } else {
            let l = new(*p);
            names.insert(*p, TX::Local(l));
            b.push(TS { sp: a.sp, k: SX::Set(TE { k: TX::Local(l), ty: a.ty, sp: a.sp }, a) });
        }
    }
    let mut own: Vec<LocalId> = set.into_iter().filter(|l| !names.contains_key(l)).collect();
    own.sort();
    own.into_iter().for_each(|l| drop(names.insert(l, TX::Local(new(l)))));
    let mut stmts = f.stmts[..f.stmts.len() - 1].to_vec();
    each_block(&mut stmts, &mut |e| if let TX::Local(l) = e.k { e.k = names[&l].clone() });
    let (at, ty) = (f.stmts.last().unwrap().sp, f.locals[*out as usize].ty);
    b.extend(stmts);
    b.push(made(v, ty, at));
    b
}
fn made(l: LocalId, ty: Ty, sp: Span) -> TS {
    // the place 0 belongs to no line of the program
    TS { k: SX::Expr(TE { k: TX::Op("list.made", vec![te(TX::Local(l), ty, sp)]), ty: UNIT, sp }), sp: Span { line: 0, ..sp } }
}
fn has_walrus(e: &TE) -> bool {
    let mut r = false;
    stmts::each_expr(e, &mut |e| r |= matches!(e.k, TX::Walrus(..) | TX::WalrusGlobal(..) | TX::Block(..)));
    r
}

/// The same for `moves = []; pos.moves(moves, False)` where it is written
fn note_made(b: &mut Vec<TS>, locals: &[Local]) {
    let mut k = 0;
    while k < b.len() {
        if let [TS { k: SX::Set(TE { k: TX::Local(l), ty, .. }, TE { k: TX::List(none), .. }), .. }, TS { k: SX::Expr(TE { k: TX::Call(_, args), .. }), sp }, rest @ ..] = &b[k..] {
            let plain = locals[*l as usize].store == Store::Plain && !locals[*l as usize].flag;
            let done = matches!(rest.first(), Some(TS { k: SX::Expr(TE { k: TX::Op("list.made", _), .. }), .. }));
            if none.is_empty() && plain && !done && args.iter().any(|x| matches!(x.k, TX::Local(m) if m == *l)) {
                let s = made(*l, *ty, *sp);
                b.insert(k + 2, s);
            }
        }
        match &mut b[k].k {
            SX::If(_, x, y) | SX::While(_, x, y) | SX::For(_, x, y) => {
                note_made(x, locals);
                note_made(y, locals);
            }
            SX::Arms(v) => v.iter_mut().for_each(|a| note_made(&mut a.body, locals)),
            SX::Try { body, handlers, orelse, finally } => {
                note_made(body, locals);
                handlers.iter_mut().for_each(|h| note_made(&mut h.body, locals));
                note_made(orelse, locals);
                note_made(finally, locals);
            }
            SX::Block(x) => note_made(x, locals),
            _ => {}
        }
        k += 1;
    }
}
