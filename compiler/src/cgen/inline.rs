//! Small functions that only compute a number, or a tuple of numbers, such as `def at(i, j): return 1.0 / ((i + j) * (i + j + 1) // 2 + i + 1)`, and small functions
//! that only store something, such as `def put(self, x, y, v): self.cells[y * self.w + x] = v`, are put in the place of their calls. The C
//! compiler would do that, too, but the passes that take checks out work on the typed tree and could not see through the call. Not with
//! --debug, whose error reports list every call.
use super::*;
use crate::ast::BinOp;
use crate::check::constants::{each_block, each_stmt};

/// Nodes of the largest function that is copied, and of all copies of it in one function
const SMALL: usize = 32;
const ALL: usize = 160;
/// The same for functions that are marked with @inline
const MARKED: usize = 120;
const ALL_MARKED: usize = 600;
/// Names of the variables of such functions start with this
pub(super) const PREFIX: &str = "$in ";

struct Small {
    body: Body,
    nodes: usize,
    marked: bool,
    /// Fields that it stores, by the class that declares them
    stores: HashSet<(Ty, u32)>,
}

impl Gen<'_> {
    pub fn inline_small(&mut self) {
        if self.opt.trace || std::env::var("CYPRA_LISTS").is_ok_and(|v| v == "off") {
            return;
        }
        self.late_tables();
        let small: HashMap<InstId, Small> = (0..self.c.insts.len() as InstId).filter_map(|i| Some((i, self.small(i)?))).collect();
        if small.is_empty() {
            return;
        }
        // errors name the function in the program text
        let mut names: Vec<InstId> = small.keys().copied().collect();
        names.sort();
        for i in names {
            stmts::deep(&small[&i].body.stmts, &mut |e| {
                let v = self.origin.entry(e.sp).or_default();
                if !v.contains(&i) {
                    v.push(i);
                }
            }, &mut |_| {});
        }
        for i in 0..self.c.insts.len() {
            let mut b = std::mem::take(&mut self.c.insts[i].body);
            // called from many places it is better called
            let mut calls: HashMap<InstId, usize> = HashMap::new();
            stmts::deep(&b.stmts, &mut |e| if let TX::Call(c, _) = &e.k { *calls.entry(*c).or_default() += 1 }, &mut |_| {});
            // a small function may call another one
            for _ in 0..3 {
                let (mut more, mut found) = (vec![], false);
                // `spawn f(x)` needs the call
                let mut spawned: HashSet<*const TE> = HashSet::new();
                stmts::deep(&b.stmts, &mut |e| if let TX::Spawn(c) = &e.k { spawned.insert(&**c); }, &mut |_| {});
                let first = b.locals.len();
                let locals = &b.locals;
                let fit = |c: InstId, args: &[TE]| small.get(&c).filter(|f| c as usize != i && calls.get(&c).is_none_or(|n| n * f.nodes <= if f.marked { ALL_MARKED } else { ALL }) && self.fits(&f.body, args));
                each_stmt(&mut b.stmts, &mut |s| {
                    let SX::Expr(TE { k: TX::Call(c, args), .. }) = &mut s.k else { return };
                    if let Some(f) = fit(*c, args).filter(|f| !returns(&f.body)) {
                        let args = std::mem::take(args);
                        s.k = SX::Block(self.unfold(f, args, locals, first, &mut more).0);
                        found = true;
                    }
                });
                each_block(&mut b.stmts, &mut |e| {
                    let at: *const TE = e;
                    let TX::Call(c, args) = &mut e.k else { return };
                    if spawned.contains(&at) {
                        return;
                    }
                    if let Some(f) = fit(*c, args).filter(|f| returns(&f.body)) {
                        let args = std::mem::take(args);
                        let (b, r) = self.unfold(f, args, locals, first, &mut more);
                        let r = r.expect("a value");
                        *e = if b.is_empty() { TE { ty: e.ty, ..r } } else { TE { ty: e.ty, sp: r.sp, k: TX::Block(b, Box::new(r)) } };
                        found = true;
                    }
                });
                b.locals.extend(more);
                if !found {
                    break;
                }
            }
            self.c.insts[i].body = b;
        }
    }

    /// Statements that set own variables to numbers, and then `return` one; or statements that store numbers
    fn small(&self, i: InstId) -> Option<Small> {
        let x = &self.c.insts[i as usize];
        if x.is_gen || x.item.is_some() || x.raises || self.self_by_ptr(i) || x.body.stmts.is_empty() || x.body.locals.iter().any(|l| l.store != Store::Plain || l.flag) {
            return None;
        }
        let number = |t: Ty| matches!(self.k(t), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool);
        let marked = x.def.has_decorator("inline");
        if x.def.has_decorator("noinline") {
            return None;
        }
        let (mut n, mut gain) = (0, marked);
        let mut count = |e: &TE| {
            let mut ok = true;
            stmts::each_expr(e, &mut |e| {
                n += 1;
                // is there a check that may go?
                gain |= match &e.k {
                    TX::Index(..) | TX::CallExtern(..) => true,
                    TX::Bin(BinOp::And, ..) => self.c.t.sh(e.ty) == INT,
                    // or arithmetic that lets a loop become vectors?
                    TX::Bin(BinOp::WAdd | BinOp::WSub | BinOp::WMul, ..) => true,
                    TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::FloorDiv | BinOp::Mod | BinOp::Div, ..) => matches!(self.k(e.ty), TyK::Int(_)) || self.c.t.is_float(e.ty),
                    _ => false,
                };
                ok &= match &e.k {
                    TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::Local(_) | TX::Global { .. } | TX::Field(..) | TX::Index(..) | TX::TupleGet(..) | TX::Neg(_) | TX::Inv(_) | TX::Not(_) | TX::Num(_)
                    | TX::Truthy(_) | TX::Bin(..) | TX::And(..) | TX::Or(..) | TX::Cond(..) | TX::Cmp(..) | TX::Cast(_, false) | TX::Op("abs" | "min2" | "max2" | "len" | "float.quotient", _) => true,
                    TX::CallExtern(i, _) => self.math_name(*i).is_some(),
                    TX::Call(c, _) => *c != i,
                    _ => false,
                };
            });
            ok
        };
        let (mut stores, mut tuple) = (HashSet::new(), false);
        for (k, s) in x.body.stmts.iter().enumerate() {
            let ok = match &s.k {
                SX::Return(Some(r)) => {
                    // `return x, y`: pairs.rs makes single variables of them
                    let parts = if let TX::Tuple(v) = &r.k { &v[..] } else { std::slice::from_ref(r) };
                    tuple |= parts.len() > 1;
                    k + 1 == x.body.stmts.len() && stores.is_empty() && self.c.t.sh(r.ty) == self.c.t.sh(x.ret) && parts.iter().all(|r| number(r.ty) && count(r))
                }
                SX::Set(TE { k: TX::Local(_), .. }, v) => number(v.ty) && count(v),
                SX::Set(p, v) | SX::Aug(p, _, v) if matches!(self.k(x.ret), TyK::Unit) && number(v.ty) && number(p.ty) => {
                    let list = matches!(&p.k, TX::Index(b, _) if matches!(self.k(b.ty), TyK::List(_)));
                    if let TX::Field(b, k, _) = &p.k {
                        stores.insert((self.field_owner(b.ty, *k)?, *k));
                    }
                    (list || matches!(&p.k, TX::Field(b, ..) if !self.is_struct(b.ty))) && count(p) && count(v)
                }
                _ => false,
            };
            if !ok {
                return None;
            }
        }
        ((gain || tuple) && n <= if marked { MARKED } else { SMALL } && (returns(&x.body) || matches!(self.k(x.ret), TyK::Unit))).then(|| Small { body: x.body.clone(), nodes: n, marked, stores })
    }

    /// Do the arguments have the types of the parameters, and is none of them an assignment, which another one could notice?
    fn fits(&self, f: &Body, args: &[TE]) -> bool {
        f.params.len() == args.len()
            && f.params.iter().zip(args).all(|(p, a)| {
                let mut plain = self.c.t.sh(f.locals[*p as usize].ty) == self.c.t.sh(a.ty);
                stmts::each_expr(a, &mut |e| plain &= !matches!(e.k, TX::Walrus(..) | TX::WalrusGlobal(..)));
                plain
            })
    }
    /// Can this argument take the place of the parameter? It has the same value during the whole call, and costs nothing.
    fn constant_arg(&self, a: &TE, locals: &[Local], f: &Small) -> bool {
        match &a.k {
            // a variable of the caller, unless it is shared with other functions
            TX::Local(l) => locals.get(*l as usize).is_some_and(|x| x.store == Store::Plain && !x.flag),
            TX::Int(_) | TX::Float(_) | TX::Bool(_) => true,
            TX::Cast(x, false) => self.constant_arg(x, locals, f),
            // an object that the caller reaches through another one
            TX::Field(b, k, _) => {
                let kept = self.field_owner(b.ty, *k).is_some_and(|t| !f.stores.contains(&(t, *k)));
                !self.is_struct(b.ty) && self.is_ptr(a.ty) && !self.late_somewhere(b.ty, *k) && kept && self.constant_arg(b, locals, f)
            }
            _ => false,
        }
    }

    /// The statements of a call of `f`, and its value. `first + more.len()` is the number of the next new variable of the calling function.
    fn unfold(&self, f: &Small, args: Vec<TE>, locals: &[Local], first: usize, more: &mut Vec<Local>) -> (Vec<TS>, Option<TE>) {
        let mut names: HashMap<LocalId, TX> = HashMap::new();
        let mut b: Vec<TS> = vec![];
        let mut stmts = f.body.stmts.clone();
        let mut set: HashSet<LocalId> = HashSet::new();
        stmts.iter().for_each(|s| if let SX::Set(TE { k: TX::Local(l), .. }, _) = &s.k { set.insert(*l); });
        let new = |l: LocalId, more: &mut Vec<Local>| {
            let x = &f.body.locals[l as usize];
            more.push(Local { name: format!("{PREFIX}{}", x.name), ..x.clone() });
            (first + more.len() - 1) as LocalId
        };
        for (p, a) in f.body.params.iter().zip(args) {
            if !set.contains(p) && self.constant_arg(&a, locals, f) {
                names.insert(*p, a.k);
            } else {
                let l = new(*p, more);
                names.insert(*p, TX::Local(l));
                b.push(TS { sp: a.sp, k: SX::Set(TE { k: TX::Local(l), ty: a.ty, sp: a.sp }, a) });
            }
        }
        for l in 0..f.body.locals.len() as LocalId {
            if set.contains(&l) && !names.contains_key(&l) {
                names.insert(l, TX::Local(new(l, more)));
            }
        }
        each_block(&mut stmts, &mut |e| if let TX::Local(l) = e.k { e.k = names[&l].clone() });
        let value = if returns(&f.body) { stmts.pop() } else { None };
        b.extend(stmts);
        (b, value.and_then(|s| if let SX::Return(r) = s.k { r } else { None }))
    }

    /// Is this a variable of a function that was put into a loop? It is set right before it is read.
    pub fn from_small(&self, l: LocalId) -> bool {
        self.f.locals[l as usize].name.starts_with(PREFIX)
    }
}

fn returns(b: &Body) -> bool {
    matches!(b.stmts.last(), Some(TS { k: SX::Return(_), .. }))
}
