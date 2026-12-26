//! One loop on the graphics card for a whole expression of arrays of the module gpu. `y = a * x + b * z - c` calls a method of gpu.ndarray for every operation, and
//! each one is a start of its own that writes a new array, which the next one reads again. A card is mostly limited by its memory, so that four operations take four times
//! as long as one loop. When a function is checked and all types are known, a tree of such calls becomes one call of a function that is written here, in the language itself:
//!
//!     @gpu
//!     def _chain_loop_1(r, a0, a1, a2, k3, k4):
//!         x0, x1, x2, z = _line(a0), _line(a1), _line(a2), _line(r)
//!         parallel for i in range(len(z)): z[i] = k3 * x0[i] + k4 * x1[i] - x2[i]
//!     def _chain_1(a0, a1, a2, a3, a4): ...      # the shapes and numbers are tested in the order of the operations, then there is one new array
//!
//! It is the loop that a programmer would write, and it is an @gpu function like others: everything that the compiler knows about them holds for it. The operations are
//! those of gpu.cyp (the lambdas of __add__ and the others are taken from there, with their places, so that an error shows the same line). `** 2` is x * x.
//! `.sum()`, `.mean()`, `.min()`, `.max()` and `a @ b` of two rows at the root collect in that loop, without any array, and `a += EXPRESSION` changes a in it.
//!
//! What cannot be shown to be the same stays as it was: operands that may have effects, or that may raise after an operation that may raise, too; operations whose
//! errors differ from one another; elements that are not numbers; functions for gpu.map that do more than calculate. `CYPRA_GPU_CHAIN=off` in the environment of the
//! compiler turns this off, `=show` prints the functions, and `check --explain` says what became one loop.
use super::constants::{each_part, each_root};
use super::syntax::each_expr_mut;
use super::*;
use crate::cgen::walk::{deep, walk_expr};
use crate::parser::Parser;

/// More arrays than this: the parts of the expression get their own loops. With the result, the memory for errors and that for sums there are eight buffers, which every card has
const MOST_ARRAYS: usize = 6;
const MOST_OPS: usize = 40;

// What can go wrong in an operation. Errors of one kind read the same, wherever they happen first
const ZERO: u8 = 1;
const OVER: u8 = 2;
const OTHER: u8 = 4;

/// Functions of C that only calculate
const MATH: [&str; 14] = ["sin", "cos", "tan", "asin", "acos", "atan", "atan2", "exp", "log", "log2", "pow", "tanh", "sqrt", "floor"];
fn bare(n: &str) -> &str {
    let n = n.strip_prefix("__builtin_").unwrap_or(n);
    n.strip_suffix('f').unwrap_or(n)
}

/// The type of the elements
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Z {
    F32,
    F64,
    Int(IntK),
}
impl PartialOrd for Z {
    fn partial_cmp(&self, o: &Z) -> Option<std::cmp::Ordering> { Some(self.cmp(o)) }
}
impl Ord for Z {
    fn cmp(&self, o: &Z) -> std::cmp::Ordering { self.name().cmp(o.name()) }
}
impl Z {
    fn name(self) -> &'static str {
        match self { Z::F32 => "f32", Z::F64 => "float", Z::Int(k) => k.name() }
    }
    fn float(self) -> bool { !matches!(self, Z::Int(_)) }
}
#[derive(Clone)]
enum Step {
    /// A method of ndarray with the body of its lambda: `x + y`, where x is an element of the array itself
    Method(Rc<FuncDef>, Rc<FuncDef>),
    /// a ** 2
    Square(Rc<FuncDef>, Rc<FuncDef>),
    /// gpu.sqrt(a)
    Named(String),
    /// gpu.map(f, a), gpu.map2(f, a, b): f is the first operand
    Given,
}
#[derive(Clone)]
enum Node {
    Leaf(usize),
    Op { step: Step, v: Vec<Node>, z: Z, fails: u8, line: u32 },
}
#[derive(Clone, Copy, PartialEq, Debug)]
enum Arg {
    Array(Z),
    Number,
    Func,
    Other,
}
#[derive(Default)]
struct Tree {
    leaves: Vec<TE>,
    ops: usize,
    /// What can go wrong in each operation that can fail, its line, and whether it can happen in the loop
    fails: Vec<(u8, u32, bool)>,
    /// Leaves that are evaluated when some operation is already done; may that one have failed?
    late: Vec<(usize, bool)>,
    /// Values of the hidden variables that keep the order of evaluation: `2.0 * f(x)` calls __rmul__ of the right side
    kept: HashMap<LocalId, Node>,
}
/// What becomes of the results
#[derive(Clone, Copy, PartialEq, Debug)]
enum End {
    /// A new array
    New,
    /// sum(), mean(), min(), max(): the method
    Whole(&'static str),
    /// a @ b and gpu.dot(a, b) of two rows: the sum of the products
    Dot,
    /// a += : the method. The first operand is the array that changes
    Into(&'static str),
}
enum Tried {
    Done(TE),
    No,
    /// Too many arrays or operations for one loop
    Large,
}

impl Checker {
    fn card_module(&self) -> Option<ModId> {
        self.modules.iter().position(|m| m.is_std && m.name == "gpu")
    }
    /// Turns the expressions of arrays on the graphics card in these statements into single loops.
    pub fn card_arrays(&mut self, fx: &Fx, stmts: &mut Vec<TS>) -> Res<()> {
        let Some(gpu) = self.card_module().filter(|g| *g != fx.module) else { return Ok(()) };
        if std::env::var_os("CYPRA_GPU_CHAIN").is_some_and(|v| v == "off") {
            return Ok(());
        }
        if !fx.is_module {
            self.card_once(fx, gpu, stmts)?;
        }
        let mut todo: Vec<*mut TE> = vec![];
        each_root(stmts, &mut |e| todo.push(e));
        while let Some(p) = todo.pop() {
            // SAFETY: the pointers refer to different parts of `stmts`, which nobody else uses meanwhile; the parts of an expression are only added
            // after it has been replaced or left as it is.
            let e = unsafe { &mut *p };
            loop {
                match self.card_try(fx, gpu, e)? {
                    Tried::Done(new) => *e = new,
                    Tried::Large if self.card_cut(fx, gpu, e)? => continue,
                    _ => {}
                }
                break;
            }
            each_part(e, &mut |x| todo.push(x));
        }
        Ok(())
    }
    /// The first large part of an expression that is too large for one loop gets a loop of its own, whose result is an operand of the rest.
    fn card_cut(&mut self, fx: &Fx, gpu: ModId, e: &mut TE) -> Res<bool> {
        let mut parts: Vec<*mut TE> = vec![];
        each_part(e, &mut |x| parts.push(x));
        for p in parts {
            // SAFETY: as above
            let x = unsafe { &mut *p };
            match self.card_try(fx, gpu, x)? {
                Tried::Done(new) => {
                    *x = new;
                    return Ok(true);
                }
                Tried::Large if self.card_cut(fx, gpu, x)? => return Ok(true),
                _ => {}
            }
        }
        Ok(false)
    }

    /// `d = p - q` and then `return (d * d).sum()`: an array that only the next statement reads, as an operand of an expression of arrays, goes into the expression there.
    /// Its place keeps a test of the shapes, so that an error is reported for the same line as before. (check/fuse.rs does the same for the arrays of the processor)
    fn card_once(&mut self, fx: &Fx, gpu: ModId, stmts: &mut Vec<TS>) -> Res<()> {
        let mut seen: HashMap<LocalId, (u32, u32, u32, u32)> = HashMap::new(); // mentioned, assigned to, assigned to for the next statement, read there
        each_list(stmts, &mut |v| for k in 1..v.len() {
            if let Some((l, n)) = self.card_next(fx, gpu, v, k - 1) {
                let x = seen.entry(l).or_default();
                (x.2, x.3) = (x.2 + 1, x.3 + n);
            }
        });
        if seen.is_empty() {
            return Ok(());
        }
        let all = std::cell::RefCell::new(&mut seen);
        deep(stmts, &mut |e| if let TX::Local(l) = e.k {
            all.borrow_mut().entry(l).and_modify(|x| x.0 += 1);
        }, &mut |s| if let SX::Set(TE { k: TX::Local(l), .. }, _) = &s.k {
            all.borrow_mut().entry(*l).and_modify(|x| x.1 += 1);
        });
        // every mention is one of these assignments or a use right behind it
        seen.retain(|_, x| x.1 == x.2 && x.0 == x.2 + x.3);
        let mut tests: Vec<(*mut TS, TE)> = vec![];
        each_list(stmts, &mut |v| for k in 1..v.len() {
            let Some((l, _)) = self.card_next(fx, gpu, v, k - 1).filter(|x| seen.contains_key(&x.0)) else { continue };
            let SX::Set(_, e) = std::mem::replace(&mut v[k - 1].k, SX::Block(vec![])) else { unreachable!() };
            let at: *mut TS = &mut v[k - 1];
            tests.push((at, e.clone()));
            each_root(&mut v[k..k + 1], &mut |x| put(x, l, &e));
        });
        for (at, e) in tests {
            let (test, sp) = (self.card_test(fx, gpu, &e)?, e.sp);
            if !self.modules[fx.module].is_std {
                self.card_remark(sp, "this needs no array of its own on the graphics card: only the next statement reads it".into());
            }
            if let Some(test) = test {
                // SAFETY: the lists have not changed since; each pointer refers to a statement of its own.
                unsafe { (*at).k = SX::Expr(test) };
            }
        }
        Ok(())
    }
    /// Is statement k an expression of arrays for a variable that statement k + 1 uses in such an expression before it does anything else? How often?
    fn card_next(&self, fx: &Fx, gpu: ModId, v: &[TS], k: usize) -> Option<(LocalId, u32)> {
        let SX::Set(TE { k: TX::Local(l), .. }, e) = &v[k].k else { return None };
        let l = *l;
        let x = &fx.locals[l as usize];
        self.card_array(e.ty)?.0?;
        if x.store != Store::Plain || x.flag || self.card_array(x.ty).map(|y| y.0) != self.card_array(e.ty).map(|y| y.0) {
            return None;
        }
        let mut t = Tree::default();
        self.card_read(fx, gpu, e, &mut t);
        let still = |x: &TE| self.card_quiet(x) && !matches!(x.k, TX::Local(m) if m == l);
        if t.ops == 0 || !t.fails.is_empty() || !t.leaves.iter().all(still) || self.card_obstacle(gpu, &t, End::New).is_some() {
            return None;
        }
        let (SX::Set(TE { k: TX::Local(_), .. }, next) | SX::Expr(next) | SX::Return(Some(next))) = &v[k + 1].k else { return None };
        self.card_uses(fx, gpu, next, l, &t, false).map(|n| (l, n))
    }
    /// How often does `e` use the variable as an operand, if everything that is evaluated before has no effect and cannot raise? More than once: only in one expression
    /// that becomes one loop together with that of the variable, `t`, so that nothing is calculated twice.
    fn card_uses(&self, fx: &Fx, gpu: ModId, e: &TE, l: LocalId, t: &Tree, inside: bool) -> Option<u32> {
        let mut n = 0;
        count(e, l, &mut n);
        if matches!(e.k, TX::Local(_)) {
            return (n == 1 && inside).then_some(1);
        }
        let step = self.card_step(gpu, e).is_some() || matches!(e.k, TX::Block(..)) && self.card_array(e.ty).is_some();
        let dot = self.card_dot(gpu, e);
        if n > 1 && (step || dot.is_some()) {
            let mut all = Tree::default();
            for x in dot.map_or(vec![e], |x| vec![x.0, x.1]) { self.card_read(fx, gpu, x, &mut all); }
            let operands = all.leaves.iter().filter(|x| matches!(x.k, TX::Local(m) if m == l)).count() as u32;
            let mut arrays: Vec<&TE> = vec![];
            for x in all.leaves.iter().chain(&t.leaves) {
                if self.card_array(x.ty).is_some() && !arrays.iter().any(|y| alike(x, y)) { arrays.push(x); }
            }
            let small = arrays.len() <= MOST_ARRAYS + 1 && all.ops + n as usize * t.ops <= MOST_OPS;
            let fine = small && all.fails.is_empty() && self.card_obstacle(gpu, &all, End::New).is_none();
            return (operands == n && fine && all.leaves.iter().all(|x| self.card_quiet(x))).then_some(n);
        }
        let mut inside = inside || step || self.card_whole(gpu, e).is_some() || dot.is_some();
        let parts: Vec<&TE> = match &e.k {
            TX::Num(a) | TX::Some(a) | TX::Neg(a) => vec![a],
            TX::Bin(_, a, b) | TX::Cmp(_, a, b) => vec![a, b],
            TX::Call(_, v) => {
                if let Some((to, _, _)) = self.card_into(gpu, e) {
                    let mut target = 0;
                    count(to, l, &mut target);
                    if target > 0 { return None; }
                    inside = false;
                }
                v.iter().collect()
            }
            TX::Tuple(v) => v.iter().collect(),
            TX::Block(s, r) => {
                let mut all: Vec<&TE> = vec![];
                for x in s {
                    match &x.k {
                        SX::Set(TE { k: TX::Local(_), .. }, v) => all.push(v),
                        _ => return None,
                    }
                }
                all.push(r);
                all
            }
            _ => return None,
        };
        for x in parts {
            let mut here = 0;
            count(x, l, &mut here);
            if here > 0 {
                return if here == n { self.card_uses(fx, gpu, x, l, t, inside) } else { None };
            }
            if !self.card_quiet(x) {
                return None;
            }
        }
        None
    }
    /// A call that raises the error of the first two shapes in `e` that do not fit together; None: there is nothing to test
    fn card_test(&mut self, fx: &Fx, gpu: ModId, e: &TE) -> Res<Option<TE>> {
        let mut t = Tree::default();
        let root = self.card_read(fx, gpu, e, &mut t);
        let mut args: Vec<TE> = vec![];
        let place: Vec<usize> = t.leaves.iter().map(|x| args.iter().position(|y| alike(x, y)).unwrap_or_else(|| {
            args.push(x.clone());
            args.len() - 1
        })).collect();
        let kinds: Vec<Arg> = args.iter().map(|x| self.card_operand(x)).collect();
        let at = Span { file: self.modules[gpu].file, line: 1, col: 1, ..e.sp };
        let mut w = Writer::new(&root, &place, &kinds, at);
        let Some(Sym::Func(map2)) = self.modules[gpu].names.get("map2").cloned() else { return Ok(None) };
        if w.tests(&root, &map2).is_none() || w.stmts.is_empty() {
            return Ok(None);
        }
        let key = format!("$card test {} {kinds:?}", form(&root, &place));
        let def = match self.json_defs.get(&key) {
            Some(d) => d.clone(),
            None => {
                let steps: String = w.steps.lines().filter(|l| l.contains("_do_")).map(|l| format!("{l}\n")).collect();
                let text = format!("def _chain_test_{}({}):\n{steps}", self.json_defs.len(), (0..args.len()).map(|k| format!("a{k}")).collect::<Vec<_>>().join(", "));
                self.card_parse(gpu, key, &text, &w)?
            }
        };
        let inst = self.instantiate(Some(fx), &def, gpu, None, None, args.iter().map(|x| x.ty).collect(), HashMap::new(), e.sp)?;
        let ty = self.insts[inst as usize].ret;
        Ok(Some(te(TX::Call(inst, args), ty, e.sp)))
    }

    // ---------------------------------------------------------------- reading the expression

    /// The type of the elements (None: no numbers) and that of the shape, if this is an array of the module gpu
    fn card_array(&self, t: Ty) -> Option<(Option<Z>, Ty)> {
        let (c, a) = self.adt(t)?;
        if self.class_def(c).name != "ndarray" || a.len() != 2 || self.classes[c as usize].module != self.card_module()? {
            return None;
        }
        let z = match self.t.k(self.t.sh(a[0])) {
            TyK::F32 => Some(Z::F32),
            TyK::F64 => Some(Z::F64),
            TyK::Int(k) => Some(Z::Int(*k)),
            _ => None,
        };
        Some((z, self.t.sh(a[1])))
    }
    /// The operation that a call stands for, and the places of its operands among the arguments: the array first
    fn card_step(&self, gpu: ModId, e: &TE) -> Option<(Step, &'static [usize])> {
        let TX::Call(i, args) = &e.k else { return None };
        let x = &self.insts[*i as usize];
        if x.module != gpu {
            return None;
        }
        let float = self.card_array(e.ty)?.0?.float();
        if let Some(me) = x.self_ty {
            self.card_array(me)?.0?;
            let (f, l) = lambda_of(&x.def)?;
            let two = |e: &TE| matches!(e.k, TX::Int(2)) || matches!(e.k, TX::Float(v) if v == 2.0);
            return match (f, args.len()) {
                ("_two", 2) if float && x.def.name == "__pow__" && (two(&args[1]) || matches!(&args[1].k, TX::Num(v) if two(v))) => Some((Step::Square(x.def.clone(), l), &[0])),
                ("_two", 2) => Some((Step::Method(x.def.clone(), l), &[0, 1])),
                ("map", 1) => Some((Step::Method(x.def.clone(), l), &[0])),
                _ => None,
            };
        }
        let arrays = |v: &[TE]| v.iter().all(|x| self.card_array(x.ty).is_some_and(|y| y.0.is_some()));
        match (x.def.name.as_str(), &args[..]) {
            ("map", [_, a]) if arrays(std::slice::from_ref(a)) => Some((Step::Given, &[0, 1])),
            ("map2", [_, v @ ..]) if v.len() == 2 && arrays(v) => Some((Step::Given, &[0, 1, 2])),
            (n, [a]) if arrays(std::slice::from_ref(a)) && maps_itself(&x.def) => Some((Step::Named(n.to_string()), &[0])),
            _ => None,
        }
    }
    fn card_operand(&self, e: &TE) -> Arg {
        if let Some((z, _)) = self.card_array(e.ty) {
            return z.map_or(Arg::Other, Arg::Array);
        }
        match self.t.k(self.t.sh(e.ty)) {
            TyK::F64 | TyK::F32 | TyK::Int(_) | TyK::Bool => Arg::Number,
            TyK::Item(_) => Arg::Func,
            _ if self.t.is_int_lit(e.ty) => Arg::Number,
            _ => Arg::Other,
        }
    }
    /// Reads the expression in the order in which it is evaluated.
    fn card_read(&self, fx: &Fx, gpu: ModId, e: &TE, t: &mut Tree) -> Node {
        if let (Some((step, order)), TX::Call(_, args)) = (self.card_step(gpu, e), &e.k) {
            let (Some((Some(z), _)), Some(fails)) = (self.card_array(e.ty), self.card_fails(&step, e, args)) else { return self.card_leaf(e, t) };
            let parts: Vec<Option<Node>> = args.iter().enumerate().map(|(k, a)| order.contains(&k).then(|| self.card_read(fx, gpu, a, t))).collect();
            t.ops += 1;
            if fails != 0 {
                t.fails.push((fails, e.sp.line, self.card_inside(&step, args)));
            }
            return Node::Op { step, v: order.iter().filter_map(|k| parts[*k].clone()).collect(), z, fails, line: e.sp.line };
        }
        if let (TX::Block(stmts, r), Some(_)) = (&e.k, self.card_array(e.ty)) {
            // hidden variables that are used once, for the order of evaluation
            let once = stmts.iter().enumerate().all(|(k, s)| match &s.k {
                SX::Set(TE { k: TX::Local(l), .. }, v) => {
                    let hidden = fx.locals.get(*l as usize).is_some_and(|x| x.name.starts_with("$t"));
                    let mut uses = 0;
                    if hidden {
                        count(r, *l, &mut uses);
                        stmts[k + 1..].iter().for_each(|s| if let SX::Set(_, v) = &s.k { count(v, *l, &mut uses) });
                    }
                    uses == 1 && self.card_operand(v) != Arg::Other
                }
                _ => false,
            });
            if once {
                for s in stmts {
                    if let SX::Set(TE { k: TX::Local(l), .. }, v) = &s.k {
                        let n = self.card_read(fx, gpu, v, t);
                        t.kept.insert(*l, n);
                    }
                }
                return self.card_read(fx, gpu, r, t);
            }
        }
        if let TX::Local(l) = &e.k {
            if let Some(n) = t.kept.remove(l) {
                return n;
            }
        }
        self.card_leaf(e, t)
    }
    fn card_leaf(&self, e: &TE, t: &mut Tree) -> Node {
        if t.ops > 0 {
            t.late.push((t.leaves.len(), !t.fails.is_empty()));
        }
        t.leaves.push(e.clone());
        Node::Leaf(t.leaves.len() - 1)
    }

    /// Has evaluating this no effect, and can it not raise? Then it does not matter whether an operation is done before or after it.
    fn card_quiet(&self, e: &TE) -> bool { self.card_still(e, false) }
    /// No effect; `named`: it may be a variable of the module that has no value yet
    fn card_still(&self, e: &TE, named: bool) -> bool {
        match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::Local(_) => true,
            TX::Global { checked, .. } => named || !checked,
            TX::Num(x) => self.card_still(x, named) && (self.t.is_float(e.ty) || self.t.sh(x.ty) == BOOL),
            TX::Neg(x) => self.t.is_float(e.ty) && self.card_still(x, named),
            TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul, a, b) => self.t.is_float(e.ty) && self.card_still(a, named) && self.card_still(b, named),
            TX::Field(b, ..) => self.kind_of(b.ty).is_some() && self.card_still(b, named),
            // a function with the numbers that it uses
            TX::MakeItem(_, v) => v.iter().all(|x| self.card_still(x, named)),
            _ => false,
        }
    }
    /// An array or a number that is found or calculated without changing anything; it may raise
    fn card_calm(&self, gpu: ModId, e: &TE) -> bool {
        if self.card_still(e, true) {
            return true;
        }
        let number = self.card_operand(e) == Arg::Number;
        let (i, args) = match &e.k {
            TX::Index(a, b) => return matches!(self.t.k(self.t.sh(a.ty)), TyK::List(_)) && self.card_calm(gpu, a) && self.card_calm(gpu, b),
            TX::TupleGet(a, _) | TX::Num(a) | TX::Neg(a) | TX::Field(a, _, false) => return self.card_calm(gpu, a),
            TX::Bin(_, a, b) => return number && self.card_calm(gpu, a) && self.card_calm(gpu, b),
            TX::Op("abs" | "min2" | "max2", v) => return number && v.iter().all(|x| self.card_calm(gpu, x)),
            TX::CallExtern(f, v) => {
                let d = &self.externs[*f as usize].def;
                return number && MATH.contains(&bare(&d.name)) && v.iter().all(|x| self.card_calm(gpu, x));
            }
            TX::Call(i, args) => (i, args),
            _ => return false,
        };
        if number {
            return self.card_pure(*i as usize, 0).is_some() && args.iter().all(|x| self.card_calm(gpu, x));
        }
        let d = &self.insts[*i as usize].def;
        let known = self.insts[*i as usize].module == gpu && (d.name.starts_with("_chain_") && !d.name.starts_with("_chain_into_") || matches!(d.name.as_str(), "dot" | "__matmul__" | "cumsum" | "copy"));
        let step = self.card_step(gpu, e).is_some_and(|(s, _)| self.card_fails(&s, e, args).is_some());
        (known || step) && args.iter().all(|x| self.card_calm(gpu, x))
    }

    // ---------------------------------------------------------------- what can fail

    /// `a / k` with floats: one test of k before the loop is enough. Can the other operations fail for single elements?
    fn card_inside(&self, s: &Step, args: &[TE]) -> bool {
        let Step::Method(m, _) = s else { return true };
        !(matches!(m.name.as_str(), "__truediv__" | "__mod__") && self.card_operand(&args[1]) == Arg::Number && matches!(self.card_operand(&args[0]), Arg::Array(z) if z.float()))
    }
    /// None: nobody knows what it does
    fn card_fails(&self, s: &Step, e: &TE, args: &[TE]) -> Option<u8> {
        let float = self.card_array(e.ty)?.0?.float();
        Some(match s {
            Step::Named(_) => 0,
            Step::Square(..) => 0,
            Step::Method(m, l) => {
                let known = |e: &TE| matches!(e.k, TX::Int(v) if v != 0) || matches!(e.k, TX::Float(v) if v != 0.0 && v.is_finite());
                if !self.card_inside(s, args) && m.name == "__truediv__" && (known(&args[1]) || matches!(&args[1].k, TX::Num(x) if known(x))) {
                    // (f32(1e-60) is 0)
                    let v = match &args[1].k { TX::Num(x) => &x.k, x => x };
                    let v = match v { TX::Int(v) => *v as f64, TX::Float(v) => *v, _ => 0.0 };
                    if v.abs() > 1e-30 { return Some(0); }
                }
                // a number that does not fit into the type of the array
                let fits = if args.len() == 2 && self.card_operand(&args[1]) == Arg::Number && !matches!(self.card_operand(&args[0]), Arg::Array(z) if z.float()) { OVER } else { 0 };
                let own = match &result(l)?.kind {
                    EK::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul, ..) | EK::Un(UnOp::Neg, _) | EK::Call(..) => if float { 0 } else { OVER },
                    EK::Bin(BinOp::Div | BinOp::Mod, ..) => ZERO,
                    _ => OTHER,
                };
                if fits != 0 && own != 0 && fits != own { OTHER } else { fits | own }
            }
            Step::Given => {
                let TyK::Item(i) = *self.t.k(self.t.sh(args[0].ty)) else { return None };
                let d = &self.items[i as usize].def;
                let mine: Vec<usize> = (0..self.insts.len()).filter(|k| Rc::ptr_eq(&self.insts[*k].def, d)).collect();
                let all = mine.iter().map(|k| self.card_pure(*k, 0)).collect::<Option<Vec<u8>>>()?;
                if all.is_empty() { return None; }
                let v = all.into_iter().fold(0, |a, b| a | b);
                if v.count_ones() > 1 { OTHER } else { v }
            }
        })
    }
    /// A function that does nothing but calculate with its arguments and with numbers from outside: what can fail in it
    fn card_pure(&self, inst: usize, depth: u32) -> Option<u8> {
        let x = &self.insts[inst];
        if depth > 8 || !x.done || x.is_gen {
            return None;
        }
        let (mut fails, mut fine) = (0u8, true);
        let mut calls: Vec<InstId> = vec![];
        let ok = std::cell::Cell::new(true);
        deep(&x.body.stmts, &mut |e| {
            let (float, int) = (self.t.is_float(e.ty), self.t.is_int(e.ty));
            match &e.k {
                TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::SelfItem | TX::Not(_) | TX::And(..) | TX::Or(..) | TX::Truthy(_) | TX::Cond(..) | TX::Block(..) => {}
                TX::Local(l) => fine &= x.body.locals.get(*l as usize).is_some_and(|l| matches!(l.store, Store::Plain | Store::Env(_)) && (!l.flag)),
                TX::Global { checked: false, .. } | TX::EnvGet(..) | TX::Cmp(..) => fine &= float || int || self.t.sh(e.ty) == BOOL,
                TX::Num(y) => {
                    let safe = float || self.t.sh(y.ty) == BOOL || matches!((self.t.k(self.t.sh(y.ty)), self.t.k(self.t.sh(e.ty))), (TyK::Int(a), TyK::Int(b)) if a.fits_in(*b));
                    if !safe && !matches!(y.k, TX::Int(_)) { fails |= OTHER; }
                }
                TX::Neg(_) | TX::Op("abs", _) => if int { fails |= OVER } else { fine &= float },
                TX::Op("min2" | "max2", _) => fine &= float || int,
                TX::Bin(op, _, b) if float => fails |= match op {
                    BinOp::Add | BinOp::Sub | BinOp::Mul => 0,
                    BinOp::Div if matches!(b.k, TX::Float(v) if v != 0.0) => 0,
                    BinOp::Div | BinOp::Mod | BinOp::FloorDiv => ZERO,
                    BinOp::Pow if matches!(b.k, TX::Float(v) if v == 2.0) => 0,
                    _ => OTHER,
                },
                TX::Bin(op, ..) if int => fails |= match op {
                    BinOp::Add | BinOp::Sub | BinOp::Mul => OVER,
                    BinOp::WAdd | BinOp::WSub | BinOp::WMul | BinOp::And | BinOp::Or | BinOp::Xor => 0,
                    _ => OTHER,
                },
                TX::Call(i, _) | TX::CallItem(i, ..) => calls.push(*i),
                TX::CallExtern(i, _) => {
                    fine &= float && MATH.contains(&bare(&self.externs[*i as usize].def.name)) && self.modules[x.module].is_std;
                }
                _ => fine = false,
            }
        }, &mut |s| match &s.k {
            SX::Set(TE { k: TX::Local(l), .. }, _) if x.body.locals.get(*l as usize).is_some_and(|l| l.store == Store::Plain) => {}
            SX::Return(Some(_)) | SX::If(..) | SX::Block(_) => {}
            _ => ok.set(false),
        });
        if !fine || !ok.get() {
            return None;
        }
        for i in calls {
            fails |= self.card_pure(i as usize, depth + 1)?;
        }
        Some(fails)
    }

    // ---------------------------------------------------------------- the ends of an expression

    /// The array of `a.sum()` and the like
    fn card_whole<'a>(&self, gpu: ModId, e: &'a TE) -> Option<(&'a TE, &'static str)> {
        let TX::Call(i, args) = &e.k else { return None };
        let x = &self.insts[*i as usize];
        let z = self.card_array(x.self_ty?)?.0?;
        let name = ["sum", "mean", "min", "max"].into_iter().find(|n| *n == x.def.name)?;
        // (whole numbers have no value that is larger than all others in every type)
        (x.module == gpu && args.len() == 1 && (z.float() || matches!(name, "sum" | "mean"))).then_some((&args[0], name))
    }
    /// The two rows of `a @ b` or gpu.dot(a, b), when their numbers are floats of one type
    fn card_dot<'a>(&self, gpu: ModId, e: &'a TE) -> Option<(&'a TE, &'a TE)> {
        let TX::Call(i, args) = &e.k else { return None };
        let x = &self.insts[*i as usize];
        let [a, b] = &args[..] else { return None };
        if x.module != gpu || !matches!(x.def.name.as_str(), "dot" | "__matmul__") {
            return None;
        }
        let ((p, s), (q, t)) = (self.card_array(a.ty)?, self.card_array(b.ty)?);
        let row = |s: Ty| matches!(self.t.k(s), TyK::Tuple(v) if v.len() == 1);
        (p? == q? && p?.float() && row(s) && row(t)).then_some((a, b))
    }
    /// `x += v` is a call of x.__iadd__(v)
    fn card_into<'a>(&self, gpu: ModId, e: &'a TE) -> Option<(&'a TE, &'a TE, &'static str)> {
        let TX::Call(i, args) = &e.k else { return None };
        let x = &self.insts[*i as usize];
        let z = self.card_array(x.self_ty?)?.0?;
        let name = ["__iadd__", "__isub__", "__imul__", "__itruediv__"].into_iter().find(|n| *n == x.def.name)?;
        let [to, v] = &args[..] else { return None };
        (x.module == gpu && self.card_array(v.ty)?.0? == z).then_some((to, v, name))
    }

    fn card_try(&mut self, fx: &Fx, gpu: ModId, e: &TE) -> Res<Tried> {
        let (whole, into, dot) = (self.card_whole(gpu, e), self.card_into(gpu, e), self.card_dot(gpu, e));
        if whole.is_none() && into.is_none() && dot.is_none() && self.card_step(gpu, e).is_none() && !matches!(&e.k, TX::Block(..) if self.card_array(e.ty).is_some()) {
            return Ok(Tried::No);
        }
        let mut t = Tree::default();
        let root = if let Some((a, b)) = dot {
            let v = vec![self.card_read(fx, gpu, a, &mut t), self.card_read(fx, gpu, b, &mut t)];
            let (Some((Some(z), _)), Some(m)) = (self.card_array(a.ty), self.card_method(gpu, "__mul__")) else { return Ok(Tried::No) };
            let Some((_, l)) = lambda_of(&m) else { return Ok(Tried::No) };
            t.ops += 1;
            Node::Op { step: Step::Method(m.clone(), l), v, z, fails: 0, line: e.sp.line }
        } else {
            self.card_read(fx, gpu, into.map(|x| x.1).or(whole.map(|x| x.0)).unwrap_or(e), &mut t)
        };
        let end = into.map(|x| End::Into(x.2)).or(whole.map(|x| End::Whole(x.1))).or(dot.map(|_| End::Dot)).unwrap_or(End::New);
        // (a ** 2 is x * x in every expression, also when it is the only operation)
        let square = matches!(&root, Node::Op { step: Step::Square(..), .. });
        if t.ops < if !matches!(end, End::New | End::Dot) || end == End::New && square { 1 } else { 2 } {
            return Ok(Tried::No);
        }
        let (own, n) = (!self.modules[fx.module].is_std, t.ops);
        if let Some(w) = self.card_obstacle(gpu, &t, end) {
            if own && n > 1 {
                self.card_remark(e.sp, format!("{n} operations on arrays of the graphics card are {n} loops: {w}"));
            }
            return Ok(Tried::No);
        }
        // one parameter for an array that is used several times; the first one is that which changes
        let same = t.leaves.iter().all(|x| self.card_calm(gpu, x));
        let mut args: Vec<TE> = into.iter().map(|x| x.0.clone()).collect();
        let mut place = vec![];
        for x in &t.leaves {
            let k = if same { args.iter().position(|y| alike(x, y)) } else { None };
            place.push(k.unwrap_or(args.len()));
            if k.is_none() {
                args.push(x.clone());
            }
        }
        let kinds: Vec<Arg> = args.iter().map(|x| self.card_operand(x)).collect();
        if kinds.iter().filter(|x| matches!(x, Arg::Array(_))).count() > MOST_ARRAYS || t.ops > MOST_OPS {
            return Ok(Tried::Large);
        }
        let def = self.card_def(gpu, &root, &place, &kinds, end, e.sp)?;
        // an error shows the line of the operation
        let at = t.fails.first().map_or(e.sp, |x| Span { line: x.1, ..e.sp });
        let tys = args.iter().map(|x| x.ty).collect();
        let inst = self.instantiate(Some(fx), &def, gpu, None, None, tys, HashMap::new(), at)?;
        if self.root_of(e).is_some_and(|i| self.par_calls.iter().any(|x| x.0 == i && x.1 == e.sp)) {
            self.par_calls.push((inst, e.sp));
        }
        let ret = self.insts[inst as usize].ret;
        self.t.unify(ret, e.ty);
        if self.t.resolve(ret) != self.t.resolve(e.ty) {
            return err(e.sp, format!("the single loop for this expression gives {} instead of {}: this is a bug in Cypra (CYPRA_GPU_CHAIN=off avoids it)", self.t.show(ret), self.t.show(e.ty)));
        }
        if own {
            let makes = match end { End::New => "makes one new array", End::Whole(_) | End::Dot => "adds up the results without a new array", End::Into(_) => "changes the array in its place" };
            self.card_remark(e.sp, format!("{n} operation{} on arrays of the graphics card became one loop, which {makes}", if n > 1 { "s" } else { "" }));
        }
        Ok(Tried::Done(te(TX::Call(inst, args), e.ty, at)))
    }
    fn root_of(&self, e: &TE) -> Option<InstId> {
        match &e.k {
            TX::Call(i, _) => Some(*i),
            TX::Block(_, r) => self.root_of(r),
            _ => None,
        }
    }
    fn card_remark(&mut self, at: Span, text: String) {
        if !self.remarks.iter().any(|x| x.0 == at && x.1 == text) {
            self.remarks.push((at, text));
        }
    }
    /// Why this expression cannot become one loop
    fn card_obstacle(&self, gpu: ModId, t: &Tree, end: End) -> Option<String> {
        let kinds: Vec<Arg> = t.leaves.iter().map(|x| self.card_operand(x)).collect();
        if kinds.contains(&Arg::Other) {
            return Some("an operand is neither an array of numbers nor a number".into());
        }
        let mut shapes = t.leaves.iter().filter_map(|x| self.card_array(x.ty)).map(|x| self.t.show(x.1));
        let first = shapes.next();
        if shapes.any(|s| first.as_ref() != Some(&s)) {
            return Some("they have different numbers of dimensions".into());
        }
        for (k, risky) in &t.late {
            let x = &t.leaves[*k];
            if !(self.card_quiet(x) || self.card_calm(gpu, x) && !risky) {
                return Some(format!("the operand at line {}, column {} may have effects, or raise after an operation that may raise, too", x.sp.line, x.sp.col));
            }
        }
        // a sum of whole numbers may get too large, too
        let mut fails = t.fails.clone();
        if let End::Whole("sum" | "mean") = end {
            if t.leaves.iter().any(|x| self.card_array(x.ty).is_some_and(|y| y.0.is_some_and(|z| !z.float()))) {
                fails.push((OVER, fails.first().map_or(0, |x| x.1), true));
            }
        }
        let first = fails.first().copied();
        if fails.len() > 1 && fails.iter().any(|x| x.0 == OTHER || Some(x.0) != first.map(|y| y.0)) {
            return Some("they can fail in different ways, and the error of the first one is the one to report".into());
        }
        if fails.iter().any(|x| Some(x.1) != first.map(|y| y.1)) {
            return Some("operations that can fail stand on several lines".into());
        }
        if matches!(end, End::Into(_)) && fails.iter().any(|x| x.2) {
            return Some("one of them can fail, and then the array must not have changed".into());
        }
        None
    }

    // ---------------------------------------------------------------- the functions

    fn card_method(&self, gpu: ModId, name: &str) -> Option<Rc<FuncDef>> {
        let Some(Sym::Class(c)) = self.modules[gpu].names.get("ndarray") else { return None };
        self.classes[*c as usize].def.methods.iter().find(|m| m.name == name).cloned()
    }
    /// The function for expressions of this form. `place`: the parameter of each leaf
    fn card_def(&mut self, gpu: ModId, root: &Node, place: &[usize], kinds: &[Arg], end: End, sp: Span) -> Res<Rc<FuncDef>> {
        let key = format!("$card {} {end:?} {kinds:?}", form(root, place));
        if let Some(d) = self.json_defs.get(&key) {
            return Ok(d.clone());
        }
        let std = |n: &str| match self.modules[gpu].names.get(n) { Some(Sym::Func(d)) => Some(d.clone()), _ => None };
        let method = |n: &str| self.card_method(gpu, n);
        let missing = || Error::new(sp, "the module gpu is not the one that the compiler knows: this is a bug in Cypra (CYPRA_GPU_CHAIN=off avoids it)");
        let id = self.json_defs.len();
        let file = self.modules[gpu].file;
        let at = Span { file, line: 1, col: 1, ..sp };
        let mut w = Writer::new(root, place, kinds, at);
        w.slowly = w.ordinary(root);
        let arrays: Vec<usize> = (0..kinds.len()).filter(|k| matches!(kinds[*k], Arg::Array(_))).collect();
        let map2 = std("map2").ok_or_else(missing)?;
        // (only sums of whole numbers can fail here: they show the line of _sum)
        let adds = std("_sum").and_then(|d| inner_line(&d)).unwrap_or(at);

        // the wrapper: tests, numbers and the new array in the order of the operations
        let shape = if let (End::Dot, Node::Op { v, .. }) = (end, root) {
            let (a, b) = (w.tests(&v[0], &map2).ok_or_else(missing)?, w.tests(&v[1], &map2).ok_or_else(missing)?);
            // its own test of the sizes
            let d = std("dot").ok_or_else(missing)?;
            for s in d.body.as_deref().unwrap_or(&[]).iter().take(2) {
                let s = put_in(s, &mut named(&["a", "b"], &[format!("a{a}"), format!("a{b}")], at)).ok_or_else(missing)?;
                let s = if w.risky { "$slowly".into() } else { w.stmt(s) };
                if s != "$slowly" { w.steps += &format!("    {s}\n"); }
            }
            if w.risky { w.steps += &format!("    if len(a{a}) != len(a{b}): return $slowly\n"); }
            a
        } else {
            w.tests(root, &map2).ok_or_else(missing)?
        };
        let z = w.kind(root);
        w.lists.insert(z);
        let mut body = String::new();
        let value = w.value(root, &mut body).ok_or_else(missing)?;
        let numbers = std::mem::take(&mut w.numbers);
        let params = |first: Option<String>| first.into_iter().chain((0..kinds.len()).filter(|k| kinds[*k] != Arg::Number).map(|k| format!("a{k}"))).chain(numbers.iter().map(|(k, z)| number(*k, *z))).collect::<Vec<_>>().join(", ");
        let lines = |extra: &str| {
            let (l, r): (Vec<String>, Vec<String>) = arrays.iter().map(|k| (format!("x{k}"), format!("_line(a{k})"))).unzip();
            if extra.is_empty() { format!("    {} = {}\n", l.join(", "), r.join(", ")) } else { format!("    {}, z = {}, _line({extra})\n", l.join(", "), r.join(", ")) }
        };
        let load = "$load";                                      // the numbers that are used more than once, see below
        let (zn, first) = (z.name(), arrays[0]);
        let (loop_, call) = match end {
            End::New => {
                let v = w.put(value);
                (format!("@gpu\ndef _chain_loop_{id}({}):\n{}    parallel for i in range(len(z)):\n{load}{body}        z[i] = {v}\n", params(Some("r".into())), lines("r")),
                    format!("    r = _fresh(n_{zn}, a{shape}.shape)\n    _chain_loop_{id}({})\n    return r\n", params(Some("r".into()))))
            }
            End::Whole(_) | End::Dot => {
                let name = if let End::Whole(n) = end { n } else { "dot" };
                let add = Expr { kind: value.kind, span: if z.float() { value.span } else { adds } };
                let v = w.put(add);
                let l = match name {
                    "sum" | "mean" | "dot" => {
                        let s = w.stmt(Stmt { kind: SK::AugAssign(word("s", adds), BinOp::Add, word("v", adds)), span: adds });
                        // (a * b is added in one step, as in every loop that adds up products)
                        if z.float() { format!("    s: {zn} = {zn}(0)\n    parallel for i in range(len(x{first})):\n{load}{body}        s += {v}\n    return s\n") }
                        else { format!("    s: {zn} = {zn}(0)\n    parallel for i in range(len(x{first})):\n{load}{body}        v = {v}\n        {s}\n    return s\n") }
                    }
                    _ => {
                        // The loops of gpu.cyp begin with the first element: when that one is no number, the result is none, either. The others do not count then
                        let far = if name == "min" { "1e999" } else { "-1e999" };
                        format!("    s: {zn} = {zn}({far})\n    odd: i32 = i32(0)\n    parallel for i in range(len(x{first})):\n{load}{body}        v = {v}\n        s = {name}(s, v)\n        odd |= i32(1) if i == 0 and v != v else i32(0)\n    return s if odd == 0 else {zn}(1e999) - {zn}(1e999)\n")
                    }
                };
                // the method as it stands in gpu.cyp, with this loop in the place of _sum(self)
                let mut text = if end == End::Dot { format!("    return _chain_loop_{id}({})\n", params(None)) } else { String::new() };
                let m = if end == End::Dot { None } else { Some(method(name).ok_or_else(missing)?) };
                for s in m.iter().flat_map(|m| m.body.as_deref().unwrap_or(&[])) {
                    let c = Expr { kind: EK::Call(bx_(word(&format!("_chain_loop_{id}"), at)), params(None).split(", ").map(|n| crate::ast::Arg { name: None, star: false, value: word(n, at) }).collect()), span: at };
                    let me = word(&format!("a{shape}"), at);
                    let s = put_in(s, &mut |x| match &x.kind {
                        EK::Call(f, v) if v.len() == 1 && matches!(&f.kind, EK::Name(n) if matches!(n.as_str(), "_sum" | "_least" | "_largest")) => Some(c.clone()),
                        EK::Name(n) if n == "self" => Some(me.clone()),
                        _ => None,
                    }).ok_or_else(missing)?;
                    let k = w.stmt(s);
                    text += &format!("    {k}\n");
                }
                (format!("@gpu\ndef _chain_loop_{id}({}):\n{}{l}", params(None), lines("")), text)
            }
            End::Into(name) => {
                let m = method(name).ok_or_else(missing)?;
                let (_, l) = lambda_of(&m).ok_or_else(missing)?;
                let e = applied(&l, &[word("v0", at), value], &mut |e| e).ok_or_else(missing)?;
                let v = w.put(e);
                let s = std("_change").and_then(|d| shape_line(&d)).and_then(|s| put_in(&s, &mut named(&["a", "b"], &["a0".into(), format!("a{shape}")], at))).ok_or_else(missing)?;
                let s = if shape == 0 { "pass".into() } else { w.stmt(s) };
                // a second name for the target gets the numbers as they are now: a loop that writes an array under two names would have to run on one core of the processor
                let apart: String = arrays.iter().filter(|k| **k > 0).map(|k| format!("    if cyg_same(a{k}._m, a0._m): a{k} = a{k}.copy()\n")).collect();
                (format!("@gpu\ndef _chain_loop_{id}({}):\n{}    parallel for i in range(len(x0)):\n{load}{body}        x0[i] = {}\n", params(None), lines(""), v),
                    format!("    {s}\n{apart}    _chain_loop_{id}({})\n    return a0\n", params(None)))
            }
        };
        // an element that is needed once stands where it is needed, as people write it
        let mut loads = String::new();
        for k in &arrays {
            let (v, mut n) = (format!("v{k}"), 0);
            w.exprs.iter_mut().for_each(|e| change(e, &mut |x| { n += matches!(&x.kind, EK::Name(m) if *m == v) as u32; None }));
            if n == 1 { w.exprs.iter_mut().for_each(|e| change(e, &mut |x| matches!(&x.kind, EK::Name(m) if *m == v).then(|| word(&format!("x{k}[i]"), at)))); }
            else if n > 1 { loads += &format!("        {v} = x{k}[i]\n"); }
        }
        let loop_ = loop_.replace(load, &loads);
        let name = if matches!(end, End::Into(_)) { format!("_chain_into_{id}") } else { format!("_chain_{id}") };
        let lists: String = w.lists.iter().map(|z| format!("    n_{0}: list[{0}] = []\n", z.name())).collect();
        let slowly = match (end, root) {
            (End::Whole(m), _) => format!("{}.{m}()", w.slowly),
            (End::Dot, Node::Op { v, .. }) => format!("dot({}, {})", w.ordinary(&v[0]), w.ordinary(&v[1])),
            _ => w.slowly.clone(),
        };
        let steps = w.steps.replace("$slowly", &slowly);
        let text = format!("{loop_}def {name}({}):\n{lists}{steps}{call}", (0..kinds.len()).map(|k| format!("a{k}")).collect::<Vec<_>>().join(", "));
        self.card_parse(gpu, key, &text, &w)
    }
    fn card_parse(&mut self, gpu: ModId, key: String, text: &str, w: &Writer) -> Res<Rc<FuncDef>> {
        if std::env::var_os("CYPRA_GPU_CHAIN").is_some_and(|v| v == "show") {
            eprintln!("{}", w.shown(text));
        }
        let mut last = None;
        for s in Parser::at_place(text, w.at)? {
            let SK::Def(d) = s.kind else { continue };
            let mut d = (*d).clone();
            if let Some(b) = &mut d.body { w.fill(b); }
            let d = Rc::new(d);
            self.modules[gpu].names.insert(d.name.clone(), Sym::Func(d.clone()));
            last = Some(d);
        }
        let d = last.expect("the function that was written");
        self.json_defs.insert(key, d.clone());
        Ok(d)
    }
}

/// Every list of statements in these, the outer ones first
fn each_list(v: &mut Vec<TS>, f: &mut dyn FnMut(&mut Vec<TS>)) {
    f(v);
    for s in v {
        match &mut s.k {
            SX::If(_, a, b) | SX::While(_, a, b) | SX::For(_, a, b) => {
                each_list(a, f);
                each_list(b, f);
            }
            SX::ParFor { body, .. } | SX::Block(body) => each_list(body, f),
            SX::Arms(v) => v.iter_mut().for_each(|a| each_list(&mut a.body, f)),
            SX::Try { body, handlers, orelse, finally } => {
                each_list(body, f);
                handlers.iter_mut().for_each(|h| each_list(&mut h.body, f));
                each_list(orelse, f);
                each_list(finally, f);
            }
            _ => {}
        }
    }
}
/// Puts `new` where `e` reads the variable.
fn put(e: &mut TE, l: LocalId, new: &TE) {
    if matches!(e.k, TX::Local(m) if m == l) {
        *e = new.clone();
    } else {
        each_part(e, &mut |x| put(x, l, new));
    }
}
fn count(e: &TE, l: LocalId, n: &mut u32) {
    if matches!(e.k, TX::Local(m) if m == l) {
        *n += 1;
    }
    if let TX::Block(s, r) = &e.k {
        let c = std::cell::RefCell::new(&mut *n);
        deep(s, &mut |x| **c.borrow_mut() += matches!(x.k, TX::Local(m) if m == l) as u32, &mut |_| {});
        count(r, l, n);
        return;
    }
    walk_expr(e, &mut |x| count(x, l, n), &mut |_| {});
}
fn alike(a: &TE, b: &TE) -> bool {
    match (&a.k, &b.k) {
        (TX::Local(x), TX::Local(y)) => x == y,
        (TX::Global { id: x, .. }, TX::Global { id: y, .. }) => x == y,
        (TX::Float(x), TX::Float(y)) => x.to_bits() == y.to_bits(),
        (TX::Int(x), TX::Int(y)) => x == y && a.ty == b.ty,
        (TX::Field(x, i, _), TX::Field(y, j, _)) => i == j && alike(x, y),
        _ => false,
    }
}
/// `return _two(lambda x, y: x + y, self, o)`: the function and the lambda
fn lambda_of(d: &FuncDef) -> Option<(&str, Rc<FuncDef>)> {
    let [Stmt { kind: SK::Return(Some(Expr { kind: EK::Call(f, v), .. })), .. }] = d.body.as_deref()? else { return None };
    let (EK::Name(f), EK::Lambda(l)) = (&f.kind, &v.first()?.value.kind) else { return None };
    Some((f, l.clone()))
}
/// The expression of a lambda
fn result(l: &FuncDef) -> Option<&Expr> {
    match l.body.as_deref()? { [Stmt { kind: SK::Return(Some(e)) | SK::Expr(e), .. }] => Some(e), _ => None }
}
/// Is this a function such as gpu.sin, which does `return map(sin, x)` for an array?
fn maps_itself(d: &FuncDef) -> bool {
    fn look(b: &[Stmt], n: &str) -> bool {
        b.iter().any(|s| match &s.kind {
            SK::If(_, a, b) => look(a, n) || look(b, n),
            SK::Return(Some(Expr { kind: EK::Call(f, v), .. })) => matches!((&f.kind, v.first().map(|x| &x.value.kind)), (EK::Name(m), Some(EK::Name(g))) if m == "map" && g == n),
            _ => false,
        })
    }
    d.params.len() == 1 && look(d.body.as_deref().unwrap_or(&[]), &d.name)
}
/// `if a.shape != b.shape: raise ...` in a function of gpu.cyp
fn shape_line(d: &FuncDef) -> Option<Stmt> {
    fn look(b: &[Stmt]) -> Option<Stmt> {
        b.iter().find_map(|s| match &s.kind {
            SK::If(_, a, _) if matches!(&a[..], [Stmt { kind: SK::Raise(_), .. }]) => Some(s.clone()),
            SK::If(_, a, b) => look(a).or_else(|| look(b)),
            _ => None,
        })
    }
    look(d.body.as_deref()?)
}
/// The place of `s += xs[i]` in _sum
fn inner_line(d: &FuncDef) -> Option<Span> {
    d.body.as_deref()?.iter().find_map(|s| if let SK::For { body, .. } = &s.kind { body.first().map(|x| x.span) } else { None })
}
fn bx_(e: Expr) -> Box<Expr> { Box::new(e) }
fn word(n: &str, span: Span) -> Expr {
    if let Some(a) = n.strip_suffix("[i]") {
        return Expr { kind: EK::Index(bx_(word(a, span)), bx_(word("i", span))), span };
    }
    Expr { kind: EK::Name(n.to_string()), span }
}
fn named<'a>(from: &'a [&'a str], to: &'a [String], at: Span) -> impl Fn(&Expr) -> Option<Expr> + 'a {
    move |x| if let EK::Name(n) = &x.kind { from.iter().position(|f| f == n).map(|k| word(&to[k], at)) } else { None }
}
fn change(e: &mut Expr, f: &mut dyn FnMut(&Expr) -> Option<Expr>) {
    match f(e) {
        Some(x) => *e = x,
        None => each_expr_mut(e, &mut |x| change(x, f)),
    }
}
/// The statement with other expressions in it
fn put_in(s: &Stmt, f: &mut dyn FnMut(&Expr) -> Option<Expr>) -> Option<Stmt> {
    let mut s = s.clone();
    fn all(s: &mut Stmt, f: &mut dyn FnMut(&Expr) -> Option<Expr>) -> bool {
        match &mut s.kind {
            SK::Return(Some(e)) | SK::Raise(Some(e)) | SK::Expr(e) | SK::Assign(_, e) => change(e, f),
            SK::If(c, a, b) => {
                change(c, f);
                return a.iter_mut().chain(b).all(|s| all(s, f));
            }
            _ => return false,
        }
        true
    }
    all(&mut s, f).then_some(s)
}
/// The expression of the lambda for these arguments; it uses each of them once
fn applied(l: &FuncDef, args: &[Expr], f: &mut dyn FnMut(Expr) -> Expr) -> Option<Expr> {
    let mut e = result(l)?.clone();
    let names: Vec<&str> = l.params.iter().map(|p| p.name.as_str()).collect();
    if names.len() != args.len() {
        return None;
    }
    change(&mut e, &mut |x| if let EK::Name(n) = &x.kind { names.iter().position(|f| f == n).map(|k| args[k].clone()) } else { None });
    Some(f(e))
}
/// The name of number k as an element of an array of type z
fn number(k: usize, z: Z) -> String { format!("k{k}_{}", z.name()) }
fn form(n: &Node, place: &[usize]) -> String {
    match n {
        Node::Leaf(k) => place[*k].to_string(),
        Node::Op { step, v, z, fails, .. } => {
            let s = match step { Step::Method(m, _) => m.name.as_str(), Step::Square(..) => "square", Step::Named(n) => n, Step::Given => "given" };
            format!("{s}:{}:{fails}({})", z.name(), v.iter().map(|x| form(x, place)).collect::<Vec<_>>().join(","))
        }
    }
}
/// The parts that occur several times
fn again(n: &Node, place: &[usize]) -> HashMap<String, Option<String>> {
    fn parts(n: &Node, place: &[usize], seen: &mut HashMap<String, u32>) {
        if let Node::Op { v, .. } = n {
            *seen.entry(form(n, place)).or_default() += 1;
            v.iter().for_each(|x| parts(x, place, seen));
        }
    }
    let mut seen = HashMap::new();
    parts(n, place, &mut seen);
    seen.into_iter().filter(|x| x.1 > 1).map(|x| (x.0, None)).collect()
}

/// Writes the text of the functions. What comes from gpu.cyp keeps its place there: it is put into the text when that has been parsed, where _put_N stands.
struct Writer<'a> {
    place: &'a [usize],
    kinds: &'a [Arg],
    at: Span,
    exprs: Vec<Expr>,
    stmts: Vec<Stmt>,
    n: usize,
    /// Parts that occur several times, and the variable that has the value once it is calculated
    twice: HashMap<String, Option<String>>,
    /// The numbers of the program in the types of the arrays that they meet
    numbers: std::collections::BTreeSet<(usize, Z)>,
    lists: std::collections::BTreeSet<Z>,
    /// The first statements of the wrapper, and whether an operation before may fail
    steps: String,
    risky: bool,
    /// The pairs of parameters whose shapes are compared already
    tested: HashSet<(usize, usize)>,
    /// The same expression with one start for every operation
    slowly: String,
}
impl<'a> Writer<'a> {
    fn new(root: &Node, place: &'a [usize], kinds: &'a [Arg], at: Span) -> Writer<'a> {
        Writer { place, kinds, at, exprs: vec![], stmts: vec![], n: 0, twice: again(root, place), numbers: Default::default(), lists: Default::default(), steps: String::new(), risky: false, tested: HashSet::new(), slowly: String::new() }
    }
    fn put(&mut self, e: Expr) -> String {
        self.exprs.push(e);
        format!("_put_{}", self.exprs.len() - 1)
    }
    fn stmt(&mut self, s: Stmt) -> String {
        self.stmts.push(s);
        format!("_do_{}()", self.stmts.len() - 1)
    }
    fn kind(&self, n: &Node) -> Z {
        match n {
            Node::Leaf(k) => match self.kinds[self.place[*k]] { Arg::Array(z) => z, _ => Z::F64 },
            Node::Op { z, .. } => *z,
        }
    }
    fn is_number(&self, n: &Node) -> bool { matches!(n, Node::Leaf(k) if self.kinds[self.place[*k]] == Arg::Number) }
    /// One operation after the other, as the program has it
    fn ordinary(&self, n: &Node) -> String {
        match n {
            Node::Leaf(k) => format!("a{}", self.place[*k]),
            Node::Op { step, v, .. } => {
                let p: Vec<String> = v.iter().map(|x| self.ordinary(x)).collect();
                match step {
                    Step::Method(m, _) => format!("{}.{}({})", p[0], m.name, p[1..].join(", ")),
                    Step::Square(m, _) => format!("{}.{}(2)", p[0], m.name),
                    Step::Named(f) => format!("{f}({})", p[0]),
                    Step::Given => format!("{}({})", if p.len() == 2 { "map" } else { "map2" }, p.join(", ")),
                }
            }
        }
    }
    /// Everything that can raise before a loop starts, in the order of the operations. Returns a parameter that has the shape of the results
    fn tests(&mut self, n: &Node, map2: &FuncDef) -> Option<usize> {
        let (step, v, fails) = match n {
            Node::Leaf(k) => return Some(self.place[*k]),
            Node::Op { step, v, fails, .. } => (step, v, *fails),
        };
        let skip = matches!(step, Step::Given) as usize;
        let mut shapes = vec![];
        for x in &v[skip..] {
            if !self.is_number(x) {
                shapes.push(self.tests(x, map2)?);
            }
        }
        let at = self.at;
        if shapes.len() == 2 && shapes[0] != shapes[1] && self.tested.insert((shapes[0], shapes[1])) {
            let (a, b) = (format!("a{}", shapes[0]), format!("a{}", shapes[1]));
            if self.risky {
                // an operation before this one may raise first: then the ordinary way finds out
                self.steps += &format!("    if {a}.shape != {b}.shape: return $slowly\n");
            } else {
                let s = put_in(&shape_line(map2)?, &mut named(&["a", "b"], &[a, b], at))?;
                let s = self.stmt(s);
                self.steps += &format!("    {s}\n");
            }
        }
        let one = |z: Z| Expr { kind: EK::Call(bx_(word("_one", at)), vec![crate::ast::Arg { name: None, star: false, value: word(&format!("n_{}", z.name()), at) }]), span: at };
        if v.len() == 2 && skip == 0 && self.is_number(&v[1]) {
            let (z, Node::Leaf(k)) = (self.kind(&v[0]), &v[1]) else { return None };
            let k = self.place[*k];
            self.lists.insert(z);
            if self.numbers.insert((k, z)) {
                self.steps += &format!("    {} = _fit(n_{}, a{k})\n", number(k, z), z.name());
            }
        }
        if fails != 0 {
            // gpu.map calculates one element before the loop, to learn its type: a / 0 raises there
            let z = self.kind(&v[skip]);
            let e = match step {
                Step::Method(_, l) if v.len() == 2 && self.is_number(&v[1]) => {
                    let Node::Leaf(k) = &v[1] else { return None };
                    Some(applied(l, &[one(z), word(&number(self.place[*k], z), at)], &mut |e| e)?)
                }
                Step::Given => {
                    let Node::Leaf(f) = &v[0] else { return None };
                    let args = v[1..].iter().map(|x| crate::ast::Arg { name: None, star: false, value: one(self.kind(x)) }).collect();
                    Some(Expr { kind: EK::Call(bx_(word(&format!("a{}", self.place[*f]), at)), args), span: at })
                }
                _ => None,
            };
            if let Some(e) = e {
                v[skip..].iter().filter(|x| !self.is_number(x)).map(|x| self.kind(x)).collect::<Vec<_>>().into_iter().for_each(|z| { self.lists.insert(z); });
                self.n += 1;
                let (n, e) = (self.n, self.put(e));
                self.steps += &format!("    t{n} = {e}\n");
            }
            self.risky = true;
        }
        Some(shapes[0])
    }
    /// The value of an element; the statements that it needs before go to `out`
    fn value(&mut self, n: &Node, out: &mut String) -> Option<Expr> {
        let at = self.at;
        let (step, v) = match n {
            Node::Leaf(k) => return Some(word(&format!("{}{}", if self.kinds[self.place[*k]] == Arg::Func { "a" } else { "v" }, self.place[*k]), at)),
            Node::Op { step, v, .. } => (step, v),
        };
        let key = form(n, self.place);
        let known = self.twice.get(&key).cloned();
        if let Some(Some(name)) = &known {
            return Some(word(name, at));
        }
        let first = self.kind(&v[0]);
        let mut args = vec![];
        for x in v {
            args.push(if let (true, Node::Leaf(k)) = (self.is_number(x), x) { word(&number(self.place[*k], first), at) } else { self.value(x, out)? });
        }
        let e = match step {
            Step::Method(_, l) => applied(l, &args, &mut |e| e)?,
            Step::Square(_, l) => applied(l, &[args.remove(0), Expr { kind: EK::Int(2), span: at }], &mut |e| e)?,
            Step::Named(f) => Expr { kind: EK::Call(bx_(word(f, at)), vec![crate::ast::Arg { name: None, star: false, value: args.remove(0) }]), span: at },
            Step::Given => Expr { kind: EK::Call(bx_(args.remove(0)), args.into_iter().map(|value| crate::ast::Arg { name: None, star: false, value }).collect()), span: at },
        };
        if known.is_none() {
            return Some(e);
        }
        self.n += 1;
        let name = format!("e{}", self.n);
        let e = self.put(e);
        *out += &format!("        {name} = {e}\n");
        self.twice.insert(key, Some(name.clone()));
        Some(word(&name, at))
    }
    /// Puts the expressions and statements into the function.
    fn fill(&self, b: &mut [Stmt]) {
        let mut find = |x: &Expr| if let EK::Name(n) = &x.kind { n.strip_prefix("_put_").and_then(|k| k.parse::<usize>().ok()).map(|k| self.exprs[k].clone()) } else { None };
        for s in b {
            if let SK::Expr(Expr { kind: EK::Call(f, _), .. }) = &s.kind {
                if let EK::Name(n) = &f.kind {
                    if let Some(k) = n.strip_prefix("_do_").and_then(|k| k.parse::<usize>().ok()) {
                        *s = self.stmts[k].clone();
                        continue;
                    }
                }
            }
            match &mut s.kind {
                SK::Expr(e) | SK::Assign(_, e) | SK::AugAssign(_, _, e) | SK::AnnAssign(_, _, Some(e)) | SK::Return(Some(e)) => change(e, &mut find),
                SK::For { body, .. } => self.fill(body),
                SK::If(c, a, b) => {
                    change(c, &mut find);
                    self.fill(a);
                    self.fill(b);
                }
                _ => {}
            }
        }
    }
    /// The text for people
    fn shown(&self, text: &str) -> String {
        let mut t = text.to_string();
        for (k, e) in self.exprs.iter().enumerate().rev() { t = t.replace(&format!("_put_{k}"), &print(e)); }
        for (k, s) in self.stmts.iter().enumerate().rev() {
            t = t.replace(&format!("_do_{k}()"), &match &s.kind {
                SK::If(c, ..) => format!("if {}: raise ...", print(c)),
                SK::Return(Some(e)) => format!("return {}", print(e)),
                SK::AugAssign(a, o, b) => format!("{} {}= {}", print(a), o.symbol(), print(b)),
                _ => "...".into(),
            });
        }
        t
    }
}
fn print(e: &Expr) -> String {
    match &e.kind {
        EK::Name(n) => n.clone(),
        EK::Int(v) => v.to_string(),
        EK::Bin(o, a, b) => format!("({} {} {})", print(a), o.symbol(), print(b)),
        EK::Un(_, a) => format!("(-{})", print(a)),
        EK::Attr(a, n) => format!("{}.{n}", print(a)),
        EK::Index(a, b) => format!("{}[{}]", print(a), print(b)),
        EK::Cmp(a, v) => format!("{}{}", print(a), v.iter().map(|(o, b)| format!(" {} {}", o.symbol(), print(b))).collect::<String>()),
        EK::Call(f, v) => format!("{}({})", print(f), v.iter().map(|x| print(&x.value)).collect::<Vec<_>>().join(", ")),
        _ => "...".into(),
    }
}
