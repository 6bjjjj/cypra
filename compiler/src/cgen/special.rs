//! Copies of functions for constant arguments: `moves_of(WHITE, out, noisy)` calls a version of moves_of in which `us` is WHITE. In the copy
//! conditions such as `us == WHITE` are decided, what they rule out is gone, and variables that are set once to a number that is known now are
//! numbers, too. The passes behind this one (ranges.rs, few.rs, inline.rs) then see constants, and so does the C compiler.
//!
//! A copy is worth its room when it decides a condition inside of a loop, or when the function is small, or when another function that it passes
//! the constant on to gets such a copy. With @inline the programmer asks for a copy for each combination of constants.
use super::*;
use crate::ast::{BinOp, CmpOp};
use crate::check::constants::{each_block, each_stmt};

/// Combinations of constants for which one function is copied
const KINDS: usize = 4;
/// Nodes of a function that is copied for any decided condition, of one that needs a decided condition in a loop, and of one with @inline
const SMALL: usize = 160;
const LARGE: usize = 500;
const ASKED: usize = 3000;
/// Nodes of all copies together
const ALL: usize = 12_000;

/// The arguments that are numbers or truth values
type Known = Vec<Option<i128>>;

#[derive(Default)]
struct Copies {
    made: HashMap<(InstId, Known), Option<InstId>>,
    kinds: HashMap<InstId, usize>,
    sizes: HashMap<InstId, usize>,
    nodes: usize,
}
#[derive(Default, Clone, Copy)]
struct Gain {
    /// Decided conditions: all, and those in loops
    all: usize,
    loops: usize,
}

impl Gen<'_> {
    pub fn special_copies(&mut self) {
        if self.opt.trace || std::env::var("CYPRA_LISTS").is_ok_and(|v| v == "off") {
            return;
        }
        let mut k = Copies::default();
        for i in 0..self.c.insts.len() as InstId {
            self.use_copies(i, &mut k);
        }
    }

    /// Lets the calls in function `i` go to copies.
    fn use_copies(&mut self, i: InstId, k: &mut Copies) {
        let mut b = std::mem::take(&mut self.c.insts[i as usize].body);
        let mut spawned: HashSet<*const TE> = HashSet::new();
        stmts::deep(&b.stmts, &mut |e| if let TX::Spawn(c) = &e.k { spawned.insert(&**c); }, &mut |_| {});
        // what the code of a module calls outside of loops runs once
        if self.c.inits.contains(&i) {
            let often = std::cell::RefCell::new(HashSet::new());
            stmts::deep(&b.stmts, &mut |_| {}, &mut |s| if let SX::For(_, x, _) | SX::While(_, x, _) = &s.k {
                stmts::deep(x, &mut |e| drop(often.borrow_mut().insert(e as *const TE)), &mut |_| {});
            });
            let often = often.into_inner();
            stmts::deep(&b.stmts, &mut |e| if matches!(e.k, TX::Call(..)) && !often.contains(&(e as *const TE)) { spawned.insert(e); }, &mut |_| {});
        }
        each_block(&mut b.stmts, &mut |e| {
            let at: *const TE = e;
            let TX::Call(f, args) = &mut e.k else { return };
            if *f == i || spawned.contains(&at) || !args.iter().any(|a| number(a).is_some()) {
                return;
            }
            let known: Known = args.iter().map(number).collect();
            if let Some(c) = self.copy_for(*f, known, k, 0) {
                *f = c;
            }
        });
        self.c.insts[i as usize].body = b;
    }

    /// The copy of `f` for these arguments, when it is worth it
    fn copy_for(&mut self, f: InstId, known: Known, k: &mut Copies, depth: u32) -> Option<InstId> {
        let f = self.canon(f);
        let key = (f, known);
        if let Some(c) = k.made.get(&key) {
            return *c;
        }
        k.made.insert(key.clone(), None); // the answer for a function that calls itself
        let x = &self.c.insts[f as usize];
        let asked = x.def.has_decorator("inline");
        if x.is_gen || x.item.is_some() || x.def.has_decorator("noinline") || x.body.stmts.is_empty() || x.body.params.len() != key.1.len() || depth > 6 || k.kinds.get(&f).is_some_and(|n| *n >= KINDS) {
            return None;
        }
        let size = *k.sizes.entry(f).or_insert_with(|| nodes(&x.body.stmts));
        if size > if asked { ASKED } else { LARGE } || k.nodes + size > ALL || !plain(&x.body) {
            return None;
        }
        let mut set = HashSet::new();
        ranges::assigned(&x.body.stmts, &mut |l| drop(set.insert(l)));
        // parameters that keep their value
        let values: HashMap<LocalId, TX> = x.body.params.iter().zip(&key.1).filter_map(|(p, v)| {
            let l = &x.body.locals[*p as usize];
            let v = v.filter(|_| !set.contains(p) && l.store == Store::Plain)?;
            match self.c.t.k(l.ty) {
                TyK::Bool => Some((*p, TX::Bool(v != 0))),
                TyK::Int(IntK::I64) => Some((*p, TX::Int(v))),
                _ => None,
            }
        }).collect();
        if values.is_empty() {
            return None;
        }
        // constants for other parameters make no other copy
        let used: Known = x.body.params.iter().zip(&key.1).map(|(p, v)| v.filter(|_| values.contains_key(p))).collect();
        if used != key.1 {
            let c = self.copy_for(f, used, k, depth + 1);
            k.made.insert(key, c);
            return c;
        }
        let mut body = x.body.clone();
        let gain = self.settle(&mut body, values);
        // a function that calls itself with other arguments would run the copy only once
        let (mut again, mut same) = (false, false);
        stmts::deep(&body.stmts, &mut |e| if let TX::Call(c, args) = &e.k {
            if self.canon_of(*c) == f {
                again = true;
                same |= args.iter().map(number).zip(&key.1).all(|(a, k)| k.is_none() || a == *k);
            }
        }, &mut |_| {});
        if again && !same {
            return None;
        }
        let mut worth = asked || gain.loops > 0 || gain.all > 0 && size <= SMALL;
        if !worth {
            // does it pass a constant on that is worth a copy there?
            let mut calls: Vec<(InstId, Known)> = vec![];
            stmts::deep(&body.stmts, &mut |e| if let TX::Call(c, args) = &e.k { if *c != f && args.iter().any(|a| number(a).is_some()) { calls.push((*c, args.iter().map(number).collect())) } }, &mut |_| {});
            let old: HashSet<(InstId, Known)> = {
                let mut v = HashSet::new();
                stmts::deep(&x.body.stmts, &mut |e| if let TX::Call(c, args) = &e.k { v.insert((*c, args.iter().map(number).collect())); }, &mut |_| {});
                v
            };
            worth = calls.into_iter().filter(|c| !old.contains(c)).any(|(c, a)| self.copy_for(c, a, k, depth + 1).is_some());
        }
        if !worth {
            return None;
        }
        let x = &self.c.insts[f as usize];
        let mut new = crate::check::Inst {
            def: x.def.clone(), module: x.module, self_ty: x.self_ty, item: None, tparams: x.tparams.clone(), params: x.params.clone(), ret: x.ret, done: true, body, is_gen: false, name: x.name.clone(),
            ret_used: false, from: x.from, raises: x.raises, known: x.known.clone(), asked: vec![], blind: self.apart.contains(&f), seen_as: x.seen_as.clone(),
        };
        // it is another function for `canon`
        new.known.extend(key.1.iter().map(|v| v.map(TX::Int)));
        let c = self.c.insts.len() as InstId;
        self.c.insts.push(new);
        *k.kinds.entry(f).or_default() += 1;
        k.nodes += size;
        k.made.insert(key, Some(c));
        self.use_copies(c, k);
        Some(c)
    }

    /// Puts the values in the place of the variables and computes what is known then.
    fn settle(&self, b: &mut Body, mut values: HashMap<LocalId, TX>) -> Gain {
        let mut gain = Gain::default();
        for _ in 0..8 {
            each_block(&mut b.stmts, &mut |e| if let TX::Local(l) = &e.k { if let Some(v) = values.get(l) { e.k = v.clone(); } });
            gain.loops += self.fold_loops(&mut b.stmts, false);
            gain.all += self.fold_all(&mut b.stmts);
            // variables that are set once, to a number: whoever reads them reads this number
            let mut times: HashMap<LocalId, u32> = HashMap::new();
            ranges::assigned(&b.stmts, &mut |l| *times.entry(l).or_default() += 1);
            values.clear();
            let (locals, params) = (&b.locals, &b.params);
            each_stmt(&mut b.stmts, &mut |s| {
                let SX::Set(TE { k: TX::Local(l), .. }, v) = &s.k else { return };
                let x = &locals[*l as usize];
                let int = matches!((self.c.t.k(x.ty), &v.k), (TyK::Int(IntK::I64), TX::Int(_)) | (TyK::Bool, TX::Bool(_)));
                if int && times.get(l) == Some(&1) && x.store == Store::Plain && !x.flag && !params.contains(l) {
                    values.insert(*l, v.k.clone());
                    s.k = SX::Block(vec![]);
                }
            });
            if values.is_empty() {
                break;
            }
        }
        gain.all += gain.loops;
        gain
    }
    /// Folds what is in loops, and counts the conditions that are decided there.
    fn fold_loops(&self, b: &mut [TS], inside: bool) -> usize {
        if inside {
            return self.fold_all(b);
        }
        let mut n = 0;
        for s in b {
            n += match &mut s.k {
                SX::While(_, x, y) | SX::For(_, x, y) => self.fold_loops(x, true) + self.fold_loops(y, false),
                SX::If(_, x, y) => self.fold_loops(x, false) + self.fold_loops(y, false),
                SX::Block(x) => self.fold_loops(x, false),
                SX::Arms(v) => v.iter_mut().map(|a| self.fold_loops(&mut a.body, false)).sum(),
                _ => 0,
            };
        }
        n
    }
    fn fold_all(&self, b: &mut [TS]) -> usize {
        let mut n = 0;
        each_block(b, &mut |e| n += self.fold_expr(e) as usize);
        each_stmt(b, &mut |s| {
            let new = match &mut s.k {
                SX::If(TE { k: TX::Bool(c), .. }, x, y) => std::mem::take(if *c { x } else { y }),
                SX::While(TE { k: TX::Bool(false), .. }, _, y) => std::mem::take(y),
                _ => return,
            };
            s.k = SX::Block(new);
        });
        n
    }
    /// Computes the value of an expression whose operands are known. Does that decide a condition?
    fn fold_expr(&self, e: &mut TE) -> bool {
        let int = |t: Ty| matches!(self.c.t.k(t), TyK::Int(IntK::I64));
        let fits = |v: i128| i64::try_from(v).is_ok().then_some(TX::Int(v));
        let (new, decides) = match &mut e.k {
            TX::Bin(op, a, b) if int(e.ty) && int(a.ty) && int(b.ty) => match (&a.k, &b.k) {
                (TX::Int(a), TX::Int(b)) => (match op {
                    BinOp::Add => fits(a + b),
                    BinOp::Sub => fits(a - b),
                    BinOp::Mul => fits(a * b),
                    BinOp::And => fits(a & b),
                    BinOp::Or => fits(a | b),
                    BinOp::Xor => fits(a ^ b),
                    BinOp::Shl if (0..62).contains(b) => fits(a << b),
                    BinOp::Shr if (0..62).contains(b) => fits(a >> b),
                    _ => None,
                }, false),
                _ => return false,
            },
            TX::Neg(a) if int(e.ty) && int(a.ty) => (if let TX::Int(v) = a.k { fits(-v) } else { None }, false),
            TX::Cmp(op, a, b) if int(a.ty) && int(b.ty) || matches!((self.c.t.k(a.ty), self.c.t.k(b.ty)), (TyK::Bool, TyK::Bool)) => {
                let (Some(a), Some(b)) = (number(a), number(b)) else { return false };
                (Some(TX::Bool(match op {
                    CmpOp::Lt => a < b,
                    CmpOp::Le => a <= b,
                    CmpOp::Gt => a > b,
                    CmpOp::Ge => a >= b,
                    CmpOp::Eq => a == b,
                    CmpOp::Ne => a != b,
                    _ => return false,
                })), false)
            }
            TX::Truthy(a) if matches!(self.c.t.k(e.ty), TyK::Bool) => (number(a).map(|v| TX::Bool(v != 0)), false),
            TX::Not(a) => (if let TX::Bool(v) = a.k { Some(TX::Bool(!v)) } else { None }, false),
            TX::And(a, b) | TX::Or(a, b) if matches!(self.c.t.k(e.ty), TyK::Bool) => {
                let TX::Bool(v) = a.k else { return false };
                let and = matches!(e.k, TX::And(..));
                let (TX::And(_, b) | TX::Or(_, b)) = &mut e.k else { unreachable!() };
                if !matches!(self.c.t.k(b.ty), TyK::Bool) {
                    return false;
                }
                (Some(if v == and { std::mem::replace(&mut b.k, TX::None) } else { TX::Bool(v) }), true)
            }
            TX::Cond(c, a, b) => {
                let TX::Bool(v) = c.k else { return false };
                let x = if v { a } else { b };
                if self.c.t.sh(x.ty) != self.c.t.sh(e.ty) {
                    return false;
                }
                (Some(std::mem::replace(&mut x.k, TX::None)), true)
            }
            _ => return false,
        };
        if let Some(k) = new {
            e.k = k;
            return decides || matches!(e.k, TX::Bool(_));
        }
        false
    }
}

fn number(e: &TE) -> Option<i128> {
    match &e.k {
        TX::Int(v) => Some(*v),
        TX::Bool(b) => Some(*b as i128),
        TX::Num(x) if matches!(x.k, TX::Bool(_)) => None,
        _ => None,
    }
}
fn nodes(b: &[TS]) -> usize {
    let n = std::cell::Cell::new(0);
    stmts::deep(b, &mut |_| n.set(n.get() + 1), &mut |_| n.set(n.get() + 1));
    n.get()
}
/// No nested functions, generators or parallel loops, which know variables by their number
fn plain(b: &Body) -> bool {
    let ok = std::cell::Cell::new(true);
    stmts::deep(&b.stmts, &mut |e| ok.set(ok.get() && !matches!(e.k, TX::MakeItem(..) | TX::EnvGet(..) | TX::SelfItem | TX::ItemFnLater(..))), &mut |s| ok.set(ok.get() && !matches!(s.k, SX::Yield(_) | SX::ParFor { .. })));
    ok.get()
}
