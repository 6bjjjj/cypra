//! One loop for a whole expression of arrays: `3.0 * x * x + 2.0 * y * z - (x + y) * 0.5` calls a method of ndarray for every operation, and each one makes a
//! new array. When a function is checked and all types are known, a tree of such calls becomes one call of a function that is written here, in Cypra:
//!
//!     def _fuse_row_1(out, o: int, x0, p0: int, x1, p1: int, k2, n: int):
//!         for j in range(n):
//!             v0 = x0[p0 + j]
//!             v1 = x1[p1 + j]
//!             out[o + j] = (v0 + v1) * k2
//!     def _fuse_1(a0, a1, a2): ...      # shapes, places and the new array, with the help of std/_np_fuse.cyp
//!
//! Every element gets the same operations in the same types and in the same order as before, so the result is the same to the last bit. What cannot be shown
//! to be the same stays as it was: an operand that may have effects or raise after an operation is done, transposed arrays (when the program runs), other
//! element types than float, f32 and int. `CYPRA_FUSE=off` turns this off, `cypra check --explain` says what became one loop, and why something did not.
use super::constants::{each_part, each_root};
use crate::cgen::walk::{deep, each_expr};
use super::*;
use crate::parser::Parser;

const FIRST: &[usize] = &[0];
const SECOND: &[usize] = &[1];
const SECOND_THIRD: &[usize] = &[1, 2];

/// More arrays or operations than this in one loop: the parts of the expression get their own loops
const MOST_ARRAYS: usize = 8;
const MOST_OPS: usize = 40;

#[derive(Clone, Copy, PartialEq, Debug)]
enum Step {
    Add,
    Sub,
    Mul,
    Div,
    Mod,
    FloorDiv,
    /// np.maximum, np.minimum
    Max,
    Min,
    Neg,
    /// x ** 2
    Square,
    /// np.sqrt(x): a line of FUNCTIONS
    Call(usize),
}
impl Step {
    fn name(self) -> &'static str {
        match self {
            Step::Add => "Add", Step::Sub => "Sub", Step::Mul => "Mul", Step::Div => "Div", Step::Mod => "Mod", Step::FloorDiv => "FloorDiv", Step::Max => "Max", Step::Min => "Min",
            Step::Neg => "Neg", Step::Square => "Square", Step::Call(k) => FUNCTIONS[k].0,
        }
    }
}
/// Functions of one number, by their name in std/_np_kernel.cyp; the function (of C, or of that file) that a loop over floats can use as vectors; are they slow?
const FUNCTIONS: [(&str, &str, bool); 27] = [
    ("Sqrt", "__builtin_sqrt", false), ("Abs", "__builtin_fabs", false), ("Floor", "__builtin_floor", false), ("Ceil", "__builtin_ceil", false), ("Trunc", "__builtin_trunc", false),
    ("Rint", "__builtin_rint", false), ("Sign", "", false), ("Exp", "", true), ("Exp2", "", true), ("Expm1", "", true), ("Log", "", true), ("Log2", "", true), ("Log10", "", true), ("Log1p", "", true),
    ("Sin", "", true), ("Cos", "", true), ("Tan", "", true), ("Asin", "", true), ("Acos", "", true), ("Atan", "", true), ("Sinh", "", true), ("Cosh", "", true), ("Tanh", "tanh_of", true), ("Asinh", "", true),
    ("Acosh", "", true), ("Atanh", "", true), ("Cbrt", "", true),
];
/// The types of elements that loops are written for
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Debug)]
enum Z {
    F64,
    F32,
    I64,
}
/// An operand: an array, a number of the program (a float, or an int or bool, which takes every type), or something else (an index)
#[derive(Clone, Copy, PartialEq, Debug)]
enum Arg {
    Array(Z),
    Float,
    Int,
    Other,
}
/// An expression of arrays; the leaves are numbers of operands, an operation knows the type of its results
#[derive(Clone)]
enum Node {
    Leaf(usize),
    Op(Step, Vec<Node>, Z),
}
#[derive(Clone, Copy, Debug)]
struct Kind {
    /// The type of the results
    z: Z,
    /// Has it functions such as exp? Then several cores pay off for less elements
    slow: bool,
    /// The sum of the elements is wanted, not the array
    sum: bool,
    /// ... divided by their number
    mean: bool,
    /// ... along the last axis, so that the result is an array with a dimension less
    axis: bool,
    /// The results go into the first array with this operation: x += ...
    into: Option<Step>,
    /// ... or into a part of the first array, whose index is the second operand: x[1:-1] = ...
    stored: bool,
}
#[derive(Default)]
struct Tree {
    leaves: Vec<TE>,
    ops: usize,
    /// Has it functions such as exp? Then several cores pay off for less elements
    slow: bool,
    /// Leaves that are evaluated when some operation is already done
    late: Vec<usize>,
    /// Values of the hidden variables that keep the order of evaluation: `2.0 * f(x)` calls __rmul__ of the right side
    kept: HashMap<LocalId, Node>,
    /// Some array has elements of another type
    odd: bool,
}

impl Checker {
    /// Turns the expressions of arrays in these statements into single loops.
    pub fn fuse_arrays(&mut self, fx: &Fx, stmts: &mut Vec<TS>) -> Res<()> {
        let Some(module) = self.fuse_module else { return Ok(()) };
        if !fx.is_module {
            self.used_once(fx, module, stmts)?;
        }
        let mut failed = None;
        let mut todo: Vec<*mut TE> = vec![];
        each_root(stmts, &mut |e| todo.push(e));
        while let Some(p) = todo.pop() {
            // SAFETY: the pointers refer to different parts of `stmts`, which nobody else uses meanwhile; the parts of an expression are only added
            // after it has been replaced or left as it is.
            let e = unsafe { &mut *p };
            if self.array_step(e).is_some() || self.whole_sum(e).is_some() || self.in_place(e).is_some() || self.stored(e).is_some() || matches!(e.k, TX::Block(..)) {
                match self.fuse(fx, module, e) {
                    Ok(Some(new)) => *e = new,
                    Ok(None) => {}
                    Err(x) => failed = Some(x),
                }
            }
            each_part(e, &mut |x| todo.push(x));
        }
        failed.map_or(Ok(()), Err)
    }

    /// `r = x * x + y` and then `total += float(r.sum())`: an array that only the next statement reads, once or as operands of one expression of arrays, goes
    /// into the expression there. Its place keeps a test of the shapes, so that an error is reported for the same line as before.
    fn used_once(&mut self, fx: &Fx, module: ModId, stmts: &mut Vec<TS>) -> Res<()> {
        let mut seen: HashMap<LocalId, (u32, u32, u32, u32)> = HashMap::new(); // mentioned, assigned to, assigned to for the next statement, read there
        each_list(stmts, &mut |v| for k in 1..v.len() {
            if let Some((l, n)) = self.for_the_next(fx, v, k - 1) {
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
        let mut names = vec![];
        each_list(stmts, &mut |v| for k in 1..v.len() {
            let Some((l, _)) = self.for_the_next(fx, v, k - 1).filter(|x| seen.contains_key(&x.0)) else { continue };
            let SX::Set(_, e) = std::mem::replace(&mut v[k - 1].k, SX::Block(vec![])) else { unreachable!() };
            let at: *mut TS = &mut v[k - 1];
            names.push((v[k - 1].sp, fx.locals[l as usize].name.clone()));
            tests.push((at, e.clone()));
            each_root(&mut v[k..k + 1], &mut |x| put(x, l, &e));
        });
        if !self.modules[fx.module].is_std {
            names.into_iter().for_each(|(at, n)| self.remark(at, format!("'{n}' needs no array of its own: only the next statement reads it")));
        }
        for (at, e) in tests {
            if let Some(test) = self.shape_test(fx, module, &e)? {
                // SAFETY: the lists have not changed since; each pointer refers to a statement of its own.
                unsafe { (*at).k = SX::Expr(test) };
            }
        }
        Ok(())
    }
    /// Is statement k an array expression for a variable that statement k + 1 reads before it does anything else? How often?
    fn for_the_next(&self, fx: &Fx, v: &[TS], k: usize) -> Option<(LocalId, u32)> {
        let SX::Set(TE { k: TX::Local(l), .. }, e) = &v[k].k else { return None };
        let l = *l;
        let x = &fx.locals[l as usize];
        self.array_step(e).or_else(|| matches!(e.k, TX::Block(..)).then_some((Step::Neg, FIRST)))?;
        if x.store != Store::Plain || x.flag || self.array_type(e.ty) != self.array_type(x.ty) {
            return None;
        }
        let mut t = Tree::default();
        self.read(fx, e, &mut t);
        if t.ops == 0 || !t.leaves.iter().all(|x| self.quiet(x) && !matches!(x.k, TX::Local(m) if m == l)) {
            return None;
        }
        let (SX::Set(TE { k: TX::Local(_), .. }, next) | SX::Expr(next) | SX::Return(Some(next))) = &v[k + 1].k else { return None };
        // (several uses copy the expression, and copies of copies grow)
        self.first_uses(fx, next, l).filter(|n| *n == 1 || *n as usize * t.ops <= 16).map(|n| (l, n))
    }
    /// How often does `e` read the variable, if everything that is evaluated before has no effect and cannot raise? More than once: only as operands of
    /// one expression of arrays, which leaves the array as it is.
    fn first_uses(&self, fx: &Fx, e: &TE, l: LocalId) -> Option<u32> {
        let mut n = 0;
        count(e, l, &mut n);
        if matches!(e.k, TX::Local(_)) {
            return (n == 1).then_some(1);
        }
        if n > 1 && (self.array_step(e).is_some() || matches!(e.k, TX::Block(..))) {
            let mut t = Tree::default();
            self.read(fx, e, &mut t);
            let operands = t.leaves.iter().filter(|x| matches!(x.k, TX::Local(m) if m == l)).count() as u32;
            if operands == n && t.leaves.iter().all(|x| self.quiet(x)) {
                return Some(n);
            }
        }
        let parts: Vec<&TE> = match &e.k {
            TX::Num(a) | TX::Some(a) | TX::Neg(a) => vec![a],
            TX::Bin(_, a, b) | TX::Cmp(_, a, b) => vec![a, b],
            TX::Call(_, v) | TX::Tuple(v) | TX::List(v) => v.iter().collect(),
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
                return if here == n { self.first_uses(fx, x, l) } else { None };
            }
            if !self.quiet(x) {
                return None;
            }
        }
        None
    }
    /// A call that raises the error of the first two shapes in `e` that do not fit together; None: there is nothing to test
    fn shape_test(&mut self, fx: &Fx, module: ModId, e: &TE) -> Res<Option<TE>> {
        let mut t = Tree::default();
        let root = self.read(fx, e, &mut t);
        let mut args: Vec<TE> = vec![];
        let place: Vec<usize> = t.leaves.iter().map(|x| args.iter().position(|y| alike(x, y)).unwrap_or_else(|| {
            args.push(x.clone());
            args.len() - 1
        })).collect();
        let arrays: Vec<Arg> = args.iter().map(|x| if self.array_type(x.ty).is_some() { Arg::Array(Z::F64) } else { Arg::Other }).collect();
        let mut shapes = vec![];
        Writer::new(&root, &place, &arrays).shape(&root, &mut shapes);
        if shapes.is_empty() {
            return Ok(None);
        }
        let key = format!("shapes {} {}", args.len(), shapes.join(";"));
        let def = match self.fuse_defs.get(&key) {
            Some(d) => d.clone(),
            None => {
                let text = format!("def _fuse_shapes_{}({}):\n    {}\n", self.fuse_defs.len(), (0..args.len()).map(|k| format!("a{k}")).collect::<Vec<_>>().join(", "), shapes.join("\n    "));
                self.fused_text(module, key, &text, e.sp)?
            }
        };
        let inst = self.instantiate(Some(fx), &def, module, None, None, args.iter().map(|x| x.ty).collect(), HashMap::new(), e.sp)?;
        let ty = self.insts[inst as usize].ret;
        Ok(Some(te(TX::Call(inst, args), ty, e.sp)))
    }

    /// Is this a call of an operator of ndarray? Which one, and the places of the left and the right side among the arguments
    fn array_step(&self, e: &TE) -> Option<(Step, &'static [usize])> {
        let TX::Call(i, args) = &e.k else { return None };
        let x = &self.insts[*i as usize];
        let (name, me) = (x.def.name.as_str(), x.self_ty?);
        if name == "__call__" {
            // np.sqrt(x): an object of the class Unary[Sqrt]; its other parameters (out, where, dtype) are not given
            let (c, a) = self.adt(me)?;
            let d = self.class_def(c);
            if !matches!(d.name.as_str(), "Unary" | "Binary") || !self.modules[self.classes[c as usize].module].is_std || args.len() < 2 || !self.quiet(&args[0]) || d.name == "Unary" && !args[2..].iter().all(|x| matches!(x.k, TX::None)) {
                return None;
            }
            let op = self.class_def(self.adt(*a.first()?)?.0).name.clone();
            if d.name == "Binary" {
                // np.maximum(x, y), np.add(x, y)
                let step = [Step::Add, Step::Sub, Step::Mul, Step::Div, Step::Mod, Step::FloorDiv, Step::Max, Step::Min].into_iter().find(|s| s.name() == op)?;
                let ours = args.len() > 2 && args[3..].iter().all(|x| matches!(x.k, TX::None)) && self.array_type(e.ty).is_some() && args[1..3].iter().any(|x| self.array_type(x.ty).is_some());
                return ours.then_some((step, SECOND_THIRD));
            }
            self.array_type(args[1].ty)?;
            return FUNCTIONS.iter().position(|f| f.0 == op).map(|k| (Step::Call(k), SECOND));
        }
        if name == "__pow__" && args.len() == 2 && self.array_type(me).is_some() {
            let two = |e: &TE| matches!(e.k, TX::Int(2)) || matches!(e.k, TX::Float(x) if x == 2.0);
            return (two(&args[1]) || matches!(&args[1].k, TX::Num(x) if two(x))).then_some((Step::Square, FIRST));
        }
        let (step, order): (Step, &'static [usize]) = match name {
            "__add__" => (Step::Add, &[0, 1]),
            "__radd__" => (Step::Add, &[1, 0]),
            "__sub__" => (Step::Sub, &[0, 1]),
            "__rsub__" => (Step::Sub, &[1, 0]),
            "__mul__" => (Step::Mul, &[0, 1]),
            "__rmul__" => (Step::Mul, &[1, 0]),
            "__truediv__" => (Step::Div, &[0, 1]),
            "__rtruediv__" => (Step::Div, &[1, 0]),
            "__mod__" => (Step::Mod, &[0, 1]),
            "__rmod__" => (Step::Mod, &[1, 0]),
            "__floordiv__" => (Step::FloorDiv, &[0, 1]),
            "__rfloordiv__" => (Step::FloorDiv, &[1, 0]),
            "__neg__" => (Step::Neg, &[0]),
            _ => return None,
        };
        (args.len() == order.len() && self.array_type(me).is_some()).then_some((step, order))
    }
    /// The element type and the number of dimensions of an ndarray
    fn array_type(&self, t: Ty) -> Option<(Ty, usize)> {
        let (c, a) = self.adt(t)?;
        if self.class_def(c).name != "ndarray" || a.len() != 2 || !self.modules[self.classes[c as usize].module].is_std {
            return None;
        }
        let TyK::Tuple(s) = self.t.k(self.t.sh(a[1])) else { return None };
        Some((self.t.sh(a[0]), s.len()))
    }

    fn element_kind(&self, t: Ty) -> Option<Z> {
        match self.t.k(self.t.sh(t)) {
            TyK::F64 => Some(Z::F64),
            TyK::F32 => Some(Z::F32),
            TyK::Int(IntK::I64) => Some(Z::I64),
            _ => None,
        }
    }
    fn operand(&self, e: &TE) -> Arg {
        if let Some((t, _)) = self.array_type(e.ty) {
            return self.element_kind(t).map_or(Arg::Other, Arg::Array);
        }
        match self.t.k(self.t.sh(e.ty)) {
            TyK::F64 => Arg::Float,
            TyK::Int(IntK::I64) | TyK::Bool => Arg::Int,
            _ if self.t.is_int_lit(e.ty) => Arg::Int,
            _ => Arg::Other,
        }
    }

    /// Reads the expression in the order in which it is evaluated.
    fn read(&self, fx: &Fx, e: &TE, t: &mut Tree) -> Node {
        if let (Some((step, order)), TX::Call(_, args)) = (self.array_step(e), &e.k) {
            let parts: Vec<Option<Node>> = args.iter().enumerate().map(|(k, a)| order.contains(&k).then(|| self.read(fx, a, t))).collect();
            t.ops += 1;
            t.slow |= matches!(step, Step::Call(k) if FUNCTIONS[k].2);
            let z = self.array_type(e.ty).and_then(|x| self.element_kind(x.0));
            t.odd |= z.is_none();
            return Node::Op(step, order.iter().filter_map(|k| parts[*k].clone()).collect(), z.unwrap_or(Z::F64));
        }
        if let (TX::Block(stmts, r), Some(_)) = (&e.k, self.array_type(e.ty)) {
            // hidden variables that are used once, for the order of evaluation
            let once = stmts.iter().enumerate().all(|(k, s)| match &s.k {
                SX::Set(TE { k: TX::Local(l), .. }, v) => {
                    let hidden = fx.locals.get(*l as usize).is_some_and(|x| x.name.starts_with("$t"));
                    let mut uses = 0;
                    if hidden {
                        count(r, *l, &mut uses);
                        stmts[k + 1..].iter().for_each(|s| if let SX::Set(_, v) = &s.k { count(v, *l, &mut uses) });
                    }
                    uses == 1 && (self.array_type(v.ty).is_some() || self.t.is_num(v.ty))
                }
                _ => false,
            });
            if once {
                for s in stmts {
                    if let SX::Set(TE { k: TX::Local(l), .. }, v) = &s.k {
                        let n = self.read(fx, v, t);
                        t.kept.insert(*l, n);
                    }
                }
                return self.read(fx, r, t);
            }
        }
        if let TX::Local(l) = &e.k {
            if let Some(n) = t.kept.remove(l) {
                return n;
            }
        }
        if t.ops > 0 {
            t.late.push(t.leaves.len());
        }
        t.leaves.push(e.clone());
        Node::Leaf(t.leaves.len() - 1)
    }

    /// Has evaluating this no effect, and can it not raise? Then it does not matter whether an operation is done before or after it.
    fn quiet(&self, e: &TE) -> bool {
        match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Bool(_) | TX::Local(_) | TX::Global { checked: false, .. } => true,
            TX::Num(x) => self.quiet(x) && (self.t.is_float(e.ty) || self.t.sh(x.ty) == BOOL),
            TX::Neg(x) => self.t.is_float(e.ty) && self.quiet(x),
            TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul, a, b) => self.t.is_float(e.ty) && self.quiet(a) && self.quiet(b),
            TX::Field(b, ..) => self.kind_of(b.ty).is_some() && self.quiet(b),
            // u[1:-1, 2:] looks at the shape only
            TX::Call(i, v) => {
                let x = &self.insts[*i as usize];
                x.def.name == "__getitem__" && v.len() == 2 && x.self_ty.is_some_and(|t| self.array_type(t).is_some()) && self.array_type(e.ty).is_some() && self.quiet(&v[0]) && self.slices(&v[1])
            }
            _ => false,
        }
    }
    /// Is this index a slice, or a tuple of slices, whose steps are not 0?
    fn slices(&self, e: &TE) -> bool {
        let number = |e: &TE| self.whole_number(e);
        match &e.k {
            TX::Tuple(v) => !v.is_empty() && v.iter().all(|x| self.slices(x)),
            TX::New(_, v, d) if self.adt(e.ty).is_some_and(|(c, _)| self.class_def(c).name == "slice") => {
                let step = |x: &TE| matches!(x.k, TX::None) || matches!(&x.k, TX::Some(n) if matches!(n.k, TX::Int(k) if k != 0));
                v.len() == 3 && d.is_empty() && number(&v[0]) && number(&v[1]) && step(&v[2])
            }
            _ => false,
        }
    }
    /// An int out of variables and sums (which overflow only beyond 64 bits), or None
    fn whole_number(&self, e: &TE) -> bool {
        match &e.k {
            TX::None => true,
            TX::Some(x) | TX::Neg(x) => self.whole_number(x),
            TX::Bin(BinOp::Add | BinOp::Sub, a, b) => self.t.is_int(e.ty) && self.whole_number(a) && self.whole_number(b),
            _ => self.quiet(e),
        }
    }

    /// The array of `a.sum()`, np.sum(a), a.mean() or a.sum(axis=-1) without other arguments; is it mean(), and is it along the last axis?
    fn whole_sum<'a>(&self, e: &'a TE) -> Option<(&'a TE, bool, bool)> {
        let TX::Call(i, args) = &e.k else { return None };
        let x = &self.insts[*i as usize];
        let ours = match x.self_ty {
            Some(me) => self.array_type(me).is_some(),
            None => self.modules[x.module].is_std && self.modules[x.module].name == "numpy",
        };
        let rest = |x: &TE| matches!(x.k, TX::None | TX::Bool(false));
        let mean = x.def.name == "mean";
        if !(mean || x.def.name == "sum") || !ours || args.is_empty() {
            return None;
        }
        let dims = self.array_type(args[0].ty)?.1 as i128;
        let last = |x: &TE| matches!(x.k, TX::Int(k) if dims > 1 && (k == -1 || k == dims - 1));
        let axis = args.len() > 1 && (last(&args[1]) || matches!(&args[1].k, TX::Some(x) if last(x)));
        args[1 + axis as usize..].iter().all(rest).then_some((&args[0], mean, axis))
    }

    /// `x += v` is a call of x.__iadd__(v): the operation, x and v, when both have the same number of dimensions
    fn in_place<'a>(&self, e: &'a TE) -> Option<(Step, &'a TE, &'a TE)> {
        let TX::Call(i, args) = &e.k else { return None };
        let x = &self.insts[*i as usize];
        let step = match x.def.name.as_str() {
            "__iadd__" => Step::Add,
            "__isub__" => Step::Sub,
            "__imul__" => Step::Mul,
            "__itruediv__" => Step::Div,
            _ => return None,
        };
        let [to, v] = &args[..] else { return None };
        (self.array_type(x.self_ty?)?.1 > 0 && self.array_type(to.ty)? == self.array_type(v.ty)? && self.quiet(to)).then_some((step, to, v))
    }

    /// `u[1:-1] = v`: u, the index and v, when all are quiet and the numbers of dimensions agree
    fn stored<'a>(&self, e: &'a TE) -> Option<(&'a TE, &'a TE, &'a TE)> {
        let TX::Call(i, args) = &e.k else { return None };
        let x = &self.insts[*i as usize];
        let [to, k, v] = &args[..] else { return None };
        (x.def.name == "__setitem__" && self.array_type(x.self_ty?)?.1 > 0 && self.array_type(to.ty)? == self.array_type(v.ty)? && self.quiet(to) && self.slices(k)).then_some((to, k, v))
    }

    fn fuse(&mut self, fx: &Fx, module: ModId, e: &TE) -> Res<Option<TE>> {
        let mut t = Tree::default();
        let (summed, into, stored) = (self.whole_sum(e), self.in_place(e), self.stored(e));
        let whole = into.map(|x| x.2).or(summed.map(|x| x.0)).or(stored.map(|x| x.2)).unwrap_or(e);
        let root = self.read(fx, whole, &mut t);
        if t.ops < if summed.is_some() || into.is_some() || stored.is_some() { 1 } else { 2 } {
            return Ok(None);
        }
        let own = !self.modules[fx.module].is_std;
        let n = t.ops;
        if let Some(w) = self.obstacle(&t, &root) {
            if own && n > 1 {
                self.remark(e.sp, format!("{n} operations on arrays make {n} new arrays: {w}"));
            }
            return Ok(None);
        }
        // one parameter for an array that is used several times; the first one is that which changes
        let same = t.leaves.iter().all(|x| self.quiet(x));
        if (into.is_some() || stored.is_some()) && !same {
            return Ok(None);
        }
        let mut args: Vec<TE> = into.iter().map(|x| x.1.clone()).chain(stored.iter().flat_map(|x| [x.0.clone(), x.1.clone()])).collect();
        let before = args.len() * stored.is_some() as usize;
        let mut place = vec![];
        for x in &t.leaves {
            let k = if same { args.iter().position(|y| alike(x, y)).filter(|k| *k >= before) } else { None };
            place.push(k.unwrap_or(args.len()));
            if k.is_none() {
                args.push(x.clone());
            }
        }
        let arrays: Vec<Arg> = args.iter().map(|x| self.operand(x)).collect();
        let z = type_of(&root, &t.leaves.iter().map(|x| self.operand(x)).collect::<Vec<_>>()).expect("a type, as there is no obstacle");
        if summed.is_some() && z == Z::I64 || matches!(into, Some((Step::Div, ..))) && z == Z::I64 {
            return Ok(None); // sums of ints have a loop of their own, and x /= y is an error for them
        }
        if arrays.iter().filter(|x| matches!(x, Arg::Array(_))).count() > MOST_ARRAYS || t.ops > MOST_OPS {
            if own {
                self.remark(e.sp, format!("{n} operations on arrays are too much for one loop: the parts of the expression get their own"));
            }
            return Ok(None);
        }
        let def = self.fused_def(module, &root, &place, &arrays, Kind { z, slow: t.slow, sum: summed.is_some(), mean: summed.is_some_and(|x| x.1), axis: summed.is_some_and(|x| x.2), into: into.map(|x| x.0), stored: stored.is_some() }, e.sp)?;
        let tys = args.iter().map(|x| x.ty).collect();
        let inst = self.instantiate(Some(fx), &def, module, None, None, tys, HashMap::new(), e.sp)?;
        let old = self.root_call(e);
        if old.is_some_and(|i| self.par_calls.iter().any(|x| x.0 == i && x.1 == e.sp)) {
            self.par_calls.push((inst, e.sp));
        }
        let ret = self.insts[inst as usize].ret;
        self.t.unify(ret, e.ty);
        if self.t.resolve(ret) != self.t.resolve(e.ty) {
            return err(e.sp, format!("the single loop for this expression gives {} instead of {}: this is a bug in Cypra (CYPRA_FUSE=off avoids it)", self.t.show(ret), self.t.show(e.ty)));
        }
        if own {
            let makes = if into.is_some() || stored.is_some() { "changes the array in its place" } else if summed.is_some() { "adds up the results without a new array" } else { "makes one new array" };
            self.remark(e.sp, format!("{n} operation{} on arrays became one loop, which {makes}", if n > 1 { "s" } else { "" }));
        }
        Ok(Some(te(TX::Call(inst, args), e.ty, e.sp)))
    }
    fn root_call(&self, e: &TE) -> Option<InstId> {
        match &e.k {
            TX::Call(i, _) => Some(*i),
            TX::Block(_, r) => self.root_call(r),
            _ => None,
        }
    }
    fn remark(&mut self, at: Span, text: String) {
        if !self.remarks.iter().any(|x| x.0 == at && x.1 == text) {
            self.remarks.push((at, text));
        }
    }

    /// Why this expression cannot become one loop
    fn obstacle(&self, t: &Tree, root: &Node) -> Option<String> {
        let args: Vec<Arg> = t.leaves.iter().map(|x| self.operand(x)).collect();
        if t.leaves.iter().any(|x| self.array_type(x.ty).is_some_and(|y| y.1 == 0)) {
            return Some("one of them has no dimensions".into());
        }
        if t.odd || t.leaves.iter().any(|x| self.array_type(x.ty).is_some_and(|y| self.element_kind(y.0).is_none())) {
            return Some("an array has elements of another type than float, f32 and int".into());
        }
        if args.contains(&Arg::Other) {
            return Some("an operand is neither an array nor an int, float or bool".into());
        }
        if type_of(root, &args).is_none() {
            return Some("an operation has no loop for these types of elements yet".into());
        }
        if let Some(k) = t.late.iter().find(|k| !self.quiet(&t.leaves[**k])) {
            let at = t.leaves[*k].sp;
            return Some(format!("the operand at line {}, column {} may have effects or raise after an operation is done", at.line, at.col));
        }
        None
    }

    /// The function for expressions of this form. `place`: the parameter of each leaf
    fn fused_def(&mut self, module: ModId, root: &Node, place: &[usize], arrays: &[Arg], kind: Kind, sp: Span) -> Res<Rc<FuncDef>> {
        let key = format!("{} {kind:?} {arrays:?}", form(root, place));
        if let Some(d) = self.fuse_defs.get(&key) {
            return Ok(d.clone());
        }
        if kind.stored || kind.into.is_some() {
            // the function that makes a new array is there for the cases that need one; its loop serves here, too
            // (`c += y * 2.0`: c is no operand of it)
            let skip = if kind.stored { 2 } else { !place.contains(&0) as usize };
            let (own, rest) = (place.iter().map(|k| k - skip).collect::<Vec<_>>(), &arrays[skip..]);
            let plain = self.fused_def(module, root, &own, rest, Kind { into: None, stored: false, ..kind }, sp)?;
            let id = self.fuse_defs.len();
            let text = match kind.into {
                Some(step) => {
                    let new = format!("{}({})", plain.name, (skip..arrays.len()).map(|k| format!("a{k}")).collect::<Vec<_>>().join(", "));
                    changing(id, root, place, arrays, kind, step, &new)
                }
                None => storing(id, root, &own, rest, kind, &plain.name),
            };
            return self.fused_text(module, key, &text, sp);
        }
        let id = self.fuse_defs.len();
        let text = source(id, root, place, arrays, kind);
        self.fused_text(module, key, &text, sp)
    }
    fn fused_text(&mut self, module: ModId, key: String, text: &str, sp: Span) -> Res<Rc<FuncDef>> {
        if std::env::var_os("CYPRA_FUSE").is_some_and(|v| v == "show") {
            eprintln!("{text}");
        }
        let at = Span { file: self.modules[module].file, line: 1, col: 1, ..sp };
        let mut last = None;
        for s in Parser::at_place(text, at)? {
            let SK::Def(d) = s.kind else { continue };
            self.modules[module].names.insert(d.name.clone(), Sym::Func(d.clone()));
            last = Some(d);
        }
        let d = last.expect("the function that was written");
        self.fuse_defs.insert(key, d.clone());
        Ok(d)
    }
}

fn count(e: &TE, l: LocalId, n: &mut u32) {
    each_expr(e, &mut |x| *n += matches!(x.k, TX::Local(m) if m == l) as u32);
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
fn alike(a: &TE, b: &TE) -> bool {
    match (&a.k, &b.k) {
        (TX::Local(x), TX::Local(y)) => x == y,
        (TX::Global { id: x, .. }, TX::Global { id: y, .. }) => x == y,
        (TX::Float(x), TX::Float(y)) => x.to_bits() == y.to_bits(),
        (TX::Int(x), TX::Int(y)) => x == y,
        (TX::Field(x, i, _), TX::Field(y, j, _)) => i == j && alike(x, y),
        _ => false,
    }
}
/// The type in which an operation calculates, by the rules of `common`, `common_weak`, `operand` and `operand1` in std/_np_kernel.cyp
fn working(s: Step, parts: &[Arg]) -> Option<Z> {
    let arrays: Vec<Z> = parts.iter().filter_map(|x| if let Arg::Array(z) = x { Some(*z) } else { None }).collect();
    let mut z = *arrays.first()?;
    for y in &arrays {
        if z != *y {
            z = Z::F64;
        }
    }
    if parts.contains(&Arg::Float) && z == Z::I64 {
        z = Z::F64;
    }
    match s {
        Step::Div if z == Z::I64 => Some(Z::F64),
        Step::Call(k) if z == Z::I64 => match FUNCTIONS[k].0 {
            "Abs" => Some(z),
            "Sign" | "Floor" | "Ceil" | "Trunc" => None,
            _ => Some(Z::F64),
        },
        _ => Some(z),
    }
}
/// The type of the results; None when an operation has none, or another one than the checker has found
fn type_of(n: &Node, args: &[Arg]) -> Option<Z> {
    let Node::Op(s, v, z) = n else { return None };
    let parts = v.iter().map(|x| match x {
        Node::Leaf(k) => Some(args[*k]),
        x => type_of(x, args).map(Arg::Array),
    }).collect::<Option<Vec<_>>>()?;
    working(*s, &parts).filter(|x| x == z)
}
fn number(k: usize, z: Z) -> String {
    format!("k{k}{}", match z { Z::F64 => "f", Z::F32 => "s", Z::I64 => "i" })
}
fn form(n: &Node, place: &[usize]) -> String {
    match n {
        Node::Leaf(usize::MAX) => "t".into(),
        Node::Leaf(k) => place[*k].to_string(),
        Node::Op(s, v, _) => format!("{}({})", s.name(), v.iter().map(|x| form(x, place)).collect::<Vec<_>>().join(",")),
    }
}

/// The parts that occur several times
fn again(n: &Node, place: &[usize]) -> HashMap<String, Option<String>> {
    let mut seen = HashMap::new();
    parts(n, place, &mut seen);
    seen.into_iter().filter(|x| x.1 > 1).map(|x| (x.0, None)).collect()
}
/// How often each part that is an operation occurs in the expression
fn parts(n: &Node, place: &[usize], seen: &mut HashMap<String, u32>) {
    if let Node::Op(_, v, _) = n {
        *seen.entry(form(n, place)).or_default() += 1;
        v.iter().for_each(|x| parts(x, place, seen));
    }
}

struct Writer<'a> {
    place: &'a [usize],
    args: &'a [Arg],
    n: usize,
    /// Parts that occur several times, and the variable that has the value once it is calculated
    twice: HashMap<String, Option<String>>,
    /// The numbers of the program in the types in which the loop uses them
    numbers: std::collections::BTreeSet<(usize, Z)>,
    /// The type of the array that changes
    into: Z,
}
impl<'a> Writer<'a> {
    fn new(root: &Node, place: &'a [usize], args: &'a [Arg]) -> Writer<'a> {
        Writer { place, args, n: 0, twice: again(root, place), numbers: Default::default(), into: Z::F64 }
    }
    fn array(&self, k: usize) -> bool {
        matches!(self.args[k], Arg::Array(_))
    }
    fn arrays(&self) -> Vec<usize> {
        (0..self.args.len()).filter(|k| self.array(*k)).collect()
    }
    fn kind(&self, x: &Node) -> Arg {
        match x {
            Node::Leaf(usize::MAX) => Arg::Array(self.into),
            Node::Leaf(k) => self.args[self.place[*k]],
            Node::Op(.., z) => Arg::Array(*z),
        }
    }
    /// A new name
    fn name(&mut self, letter: char) -> String {
        self.n += 1;
        format!("{letter}{}", self.n)
    }
    /// The value of an element in the type `z`; the statements that it needs before go to `out`
    fn value(&mut self, x: &Node, z: Z, out: &mut Vec<String>) -> String {
        if let (Node::Leaf(k), Arg::Float | Arg::Int) = (x, self.kind(x)) {
            let k = self.place[*k];
            self.numbers.insert((k, z));
            return number(k, z);
        }
        let key = form(x, self.place);
        let known = self.twice.get(&key).cloned();
        let v = match known {
            Some(Some(name)) => name,
            Some(None) => {
                let v = self.calculated(x, out);
                let name = self.name('e');
                out.push(format!("{name} = {v}"));
                self.twice.insert(key, Some(name.clone()));
                name
            }
            None => self.calculated(x, out),
        };
        if self.kind(x) == Arg::Array(z) { v } else { format!("float({v})") }
    }
    /// The value in the type that it has. Division by zero gives inf or nan as for whole arrays, ints wrap around.
    fn calculated(&mut self, x: &Node, out: &mut Vec<String>) -> String {
        let Node::Op(s, v, _) = x else {
            let Node::Leaf(k) = x else { unreachable!() };
            return if *k == usize::MAX { "v0".into() } else { format!("v{}", self.place[*k]) };
        };
        let parts: Vec<Arg> = v.iter().map(|y| self.kind(y)).collect();
        let z = working(*s, &parts).expect("a type for each operation");
        let (one, wrap) = (match z { Z::F64 => "1.0", Z::F32 => "one", Z::I64 => "1" }, if z == Z::I64 { "%" } else { "" });
        let a = self.value(&v[0], z, out);
        let mut keep = |w: &mut Self, letter: char, text: String| {
            let name = w.name(letter);
            out.push(format!("{name} = {text}"));
            name
        };
        match s {
            Step::Neg => return if z == Z::I64 { format!("(0 -% {a})") } else { format!("(-{a})") },
            Step::Square => {
                let w = keep(self, 'w', a);
                return format!("({w} *{wrap} {w})");
            }
            Step::Call(k) if z == Z::I64 => {
                debug_assert_eq!(FUNCTIONS[*k].0, "Abs");
                let w = keep(self, 'w', a);
                return format!("({w} if {w} >= 0 else 0 -% {w})");
            }
            Step::Call(k) if z == Z::F64 && !FUNCTIONS[*k].1.is_empty() => return format!("{}({a})", FUNCTIONS[*k].1),
            Step::Call(k) => return format!("apply1({}(), {one}, {a})", FUNCTIONS[*k].0),
            _ => {}
        }
        // the first value is calculated before what the second one needs
        let a = if matches!(s, Step::Max | Step::Min) { keep(self, 'u', a) } else { a };
        let b = self.value(&v[1], z, out);
        let mut keep = |w: &mut Self, letter: char, text: String| {
            let name = w.name(letter);
            out.push(format!("{name} = {text}"));
            name
        };
        match s {
            Step::Add => format!("({a} +{wrap} {b})"),
            Step::Sub => format!("({a} -{wrap} {b})"),
            Step::Mul => format!("({a} *{wrap} {b})"),
            Step::Max | Step::Min => {
                let b = keep(self, 'd', b);
                format!("({a} if ({a} {} {b}) | ({a} != {a}) else {b})", if *s == Step::Max { ">" } else { "<" })
            }
            Step::Div => format!("__quotient({a}, {b})"),
            _ => format!("apply({}(), {one}, {a}, {b})", s.name()),
        }
    }
    /// The numbers as parameters, and the statements that give them their types
    fn given(&self) -> (String, String) {
        let single = self.args.iter().position(|x| *x == Arg::Array(Z::F32));
        let zero = |z: Z| match z { Z::F64 => "0.0".to_string(), Z::I64 => "0".into(), Z::F32 => format!("zero_of(a{}._d)", single.expect("an array of f32")) };
        (self.numbers.iter().map(|(k, z)| format!("{}, ", number(*k, *z))).collect(), self.numbers.iter().map(|(k, z)| format!("{} = fit({}, a{k})\n", number(*k, *z), zero(*z))).collect())
    }
    /// The same expression, one operation and one array after the other
    fn slowly(&self, x: &Node) -> String {
        match x {
            Node::Leaf(k) => format!("a{}", self.place[*k]),
            Node::Op(Step::Square, v, _) => format!("to_power({}, 2)", self.slowly(&v[0])),
            Node::Op(s, v, _) if v.len() == 1 => format!("unary({}(), {})", s.name(), self.slowly(&v[0])),
            Node::Op(s, v, _) => format!("binary({}(), {}, {})", s.name(), self.slowly(&v[0]), self.slowly(&v[1])),
        }
    }
    /// The name of the shape of a part, "" for a number; errors come in the order of the operations
    fn shape(&mut self, x: &Node, out: &mut Vec<String>) -> String {
        match x {
            Node::Leaf(k) if self.array(self.place[*k]) => format!("a{}.shape", self.place[*k]),
            Node::Leaf(_) => String::new(),
            Node::Op(_, v, _) => {
                let parts: Vec<String> = v.iter().map(|y| self.shape(y, out)).filter(|s| !s.is_empty()).collect();
                if parts.len() < 2 || parts[0] == parts[1] {
                    return parts[0].clone();
                }
                self.n += 1;
                out.push(format!("s{} = broadcast({}, {})", self.n, parts[0], parts[1]));
                format!("s{}", self.n)
            }
        }
    }
}

fn source(id: usize, root: &Node, place: &[usize], args: &[Arg], kind: Kind) -> String {
    let Kind { z, slow, sum, mean, axis, .. } = kind;
    let sum_of = |s: String| if mean { format!("averaged({s}, n)") } else { s };
    let mut w = Writer::new(root, place, args);
    let all = w.arrays();
    let each = |f: &dyn Fn(usize) -> String, sep: &str| all.iter().map(|k| f(*k)).collect::<Vec<_>>().join(sep);
    let mut body = vec![];
    let value = w.value(root, z, &mut body);
    let (given, numbers) = w.given();
    // one element, number j of the row
    let element = |o: &str, indent: &str| {
        let mut s: String = all.iter().map(|k| format!("{indent}v{k} = x{k}[p{k} + j]\n")).collect();
        body.iter().for_each(|b| s += &format!("{indent}{b}\n"));
        s + &format!("{indent}out[{o}j] = {value}\n")
    };
    let mut t = format!("def _fuse_row_{id}(out, o: int, {}, {given}one, n: int):\n    for j in range(n):\n{}", each(&|k| format!("x{k}, p{k}: int"), ", "), element("o + ", "        "));
    if sum {
        // the halves of sum_float in std/_np_kernel.cyp, so that the sum is the same to the last bit
        t += &format!("def _fuse_add_{id}(b, lo: int, {}, {given}one, n: int):\n", each(&|k| format!("x{k}, p{k}: int"), ", "));
        t += &format!("    if n <= PART:\n        _fuse_row_{id}(b, 0, {}, {given}one, n)\n        return sum_float(b, 0, 1, n)\n    h = n // 2\n    h -= h % 8\n", each(&|k| format!("x{k}, p{k} + lo"), ", "));
        let same = each(&|k| format!("x{k}, p{k}"), ", ");
        t += &format!("    return _fuse_add_{id}(b, lo, {same}, {given}one, h) + _fuse_add_{id}(b, lo + h, {same}, {given}one, n - h)\n");
        let leaves = each(&|k| format!("l{k}"), ", ");
        t += &format!("def _fuse_flow_{id}(f, w: Walk, {leaves}, {given}one, n: int):\n    if n > PART:\n        h = n // 2\n        h -= h % 8\n        s = _fuse_flow_{id}(f, w, {leaves}, {given}one, h)\n");
        t += &format!("        return s + _fuse_flow_{id}(f, w, {leaves}, {given}one, n - h)\n    while f.wants(n):\n        w.more()\n{}", each(&|k| format!("        l{k}.step(w)\n"), ""));
        t += &format!("        _fuse_row_{id}(f.b, f.end, {}, {given}one, w.n)\n        f.end += w.n\n    return f.add(n)\n", each(&|k| format!("l{k}.y, l{k}.q"), ", "));
    }
    t += &format!("def _fuse_{id}({}):\n", (0..args.len()).map(|k| format!("a{k}")).collect::<Vec<_>>().join(", "));
    let mut shapes = vec![];
    let full = w.shape(root, &mut shapes);
    shapes.iter().for_each(|s| t += &format!("    {s}\n"));
    let slowly = if axis { format!("{}{}, -1)", if mean { "mean(" } else { "reduce(Sum(), " }, w.slowly(root)) } else if mean { format!("mean({})", w.slowly(root)) } else if sum { format!("reduce_all(Sum(), {})", w.slowly(root)) } else { w.slowly(root) };
    t += &format!("    full = {full}\n    if not ({}): return {slowly}\n", each(&|k| format!("by_rows(a{k})"), " and "));
    t += &format!("{}    n = count(full)\n", start(z, args));
    numbers.lines().for_each(|x| t += &format!("    {x}\n"));
    let in_line = each(&|k| format!("in_line(a{k}, full)"), " and ");
    if axis {
        // the results come in the order of the rows, and every row takes its own
        t += &format!("    m = pick(full, len(full) - 1)\n    if n == 0: return {slowly}\n    shape = drop(full, len(full) - 1)\n    rows = n // m\n    out = new(rows, z)\n");
        let row = |s: String| if mean { format!("averaged({s}, m)") } else { s };
        t += &format!("    if n >= PARALLEL_CHEAP and m >= 64 and {in_line}:\n");
        all.iter().for_each(|k| t += &format!("        x{k}, p{k} = a{k}._d, a{k}._o\n"));
        t += &format!("        parallel for i in range(rows): out[i] = {}\n", row(format!("_fuse_add_{id}(new(min(m, PART), z), i * m, {}, {given}one, m)", each(&|k| format!("x{k}, p{k}"), ", "))));
        t += "    else:\n        w = Walk(ints(full))\n        f = Flow(new(5 * PART, z))\n";
        all.iter().for_each(|k| t += &format!("        l{k} = leaf(a{k}, full, w)\n"));
        t += &format!("        for i in range(rows): out[i] = {}\n", row(format!("_fuse_flow_{id}(f, w, {}, {given}one, m)", each(&|k| format!("l{k}"), ", "))));
        t += "    return ndarray(out, 0, shape, steps(shape))\n";
        return t;
    }
    if sum {
        let places = each(&|k| format!("a{k}._d, a{k}._o"), ", ");
        t += &format!("    if {in_line}:\n        if n < {}: return {}\n", if slow { "PARALLEL_HEAVY" } else { "PARALLEL_CHEAP" }, sum_of(format!("_fuse_add_{id}(new(min(n, PART), z), 0, {places}, {given}one, n)")));
        all.iter().for_each(|k| t += &format!("        x{k}, p{k} = a{k}._d, a{k}._o\n"));
        t += &format!("        at, size = pieces(0, 1, n)\n        part = new(len(at), z)\n        parallel for i in range(len(at)): part[i] = _fuse_add_{id}(new(PART, z), at[i], {}, {given}one, size[i])\n        return {}\n", each(&|k| format!("x{k}, p{k}"), ", "), sum_of("joined(part)".into()));
    }
    if sum {
        // arrays that are repeated or gathered: the results of one piece after the other go through a small list
        t += "    w = Walk(ints(full))\n";
        all.iter().for_each(|k| t += &format!("    l{k} = leaf(a{k}, full, w)\n"));
        t += &format!("    return {}\n", sum_of(format!("_fuse_flow_{id}(Flow(new(5 * PART, z)), w, {}, {given}one, n)", each(&|k| format!("l{k}"), ", "))));
        return t;
    }
    t += "    out = unset(n, z)\n";
    t += &format!("    if {in_line}:\n        if n < {}: _fuse_row_{id}(out, 0, {}, {given}one, n)\n        else:\n", if slow { "PARALLEL_HEAVY" } else { "PARALLEL_CHEAP" }, each(&|k| format!("a{k}._d, a{k}._o"), ", "));
    all.iter().for_each(|k| t += &format!("            x{k}, p{k} = a{k}._d, a{k}._o\n"));
    t += &format!("            parallel for j in range(n):\n{}        return ndarray(out, 0, full, steps(full))\n", element("", "                "));
    t += "    w = Walk(ints(full))\n";
    all.iter().for_each(|k| t += &format!("    l{k} = leaf(a{k}, full, w)\n"));
    t += "    while w.more():\n";
    all.iter().for_each(|k| t += &format!("        l{k}.step(w)\n"));
    t += &format!("        _fuse_row_{id}(out, w.lo, {}, {given}one, w.n)\n", each(&|k| format!("l{k}.y, l{k}.q"), ", "));
    t + "    return ndarray(out, 0, full, steps(full))\n"
}

/// The zero of the results, and the one that loops over f32 need
fn start(z: Z, args: &[Arg]) -> String {
    let single = args.iter().position(|x| *x == Arg::Array(Z::F32));
    let zero = match (z, single) { (Z::F32, Some(k)) => format!("zero_of(a{k}._d)"), (Z::I64, _) => "0".into(), _ => "0.0".into() };
    format!("    z = {zero}\n    one = {}\n", single.map_or("1.0".into(), |k| format!("one_like(zero_of(a{k}._d))")))
}

/// `t += EXPRESSION`: number 0 is the array t, `new` makes an array of the expression. In its place only when every other array lies in the order of the rows and is no part of t that is shifted.
fn changing(id: usize, root: &Node, place: &[usize], args: &[Arg], kind: Kind, step: Step, new: &str) -> String {
    let mut w = Writer::new(root, place, args);
    w.into = kind.z;
    let others: Vec<usize> = w.arrays().into_iter().filter(|k| *k > 0).collect();
    let each = |f: &dyn Fn(usize) -> String| others.iter().map(|k| f(*k)).collect::<String>();
    // t op= EXPRESSION for one element, as the expression `t op (EXPRESSION)`
    let whole = Node::Op(step, vec![Node::Leaf(usize::MAX), root.clone()], kind.z);
    let mut body = vec![];
    let value = w.value(&whole, kind.z, &mut body);
    let (given, numbers) = w.given();
    let element = |indent: &str| {
        let mut s = format!("{indent}v0 = t[q + j]\n") + &each(&|k| format!("{indent}v{k} = x{k}[p{k} + j]\n"));
        body.iter().for_each(|b| s += &format!("{indent}{b}\n"));
        s + &format!("{indent}t[q + j] = {value}\n")
    };
    let mut s = format!("def _fuse_row_{id}(t, q: int, {}{given}one, n: int):\n    for j in range(n):\n{}", each(&|k| format!("x{k}, p{k}: int, ")), element("        "));
    s += &format!("def _fuse_{id}({}):\n", (0..args.len()).map(|k| format!("a{k}")).collect::<Vec<_>>().join(", "));
    let slowly = format!("inplace({}(), a0, {new})", step.name());
    let mut shapes = vec![];
    let full = w.shape(root, &mut shapes);
    shapes.iter().for_each(|x| s += &format!("    {x}\n"));
    s += &format!("    full = {full}\n    if full != a0.shape or not plain(a0): return {slowly}\n");
    s += &each(&|k| format!("    if not in_line(a{k}, full) or shares(a{k}, a0) and a{k}._o != a0._o: return {slowly}\n"));
    s += &format!("{}    n = count(full)\n", start(kind.z, args));
    numbers.lines().for_each(|x| s += &format!("    {x}\n"));
    s += &format!("    if n < {}: _fuse_row_{id}(a0._d, a0._o, {}{given}one, n)\n    else:\n        t, q = a0._d, a0._o\n", if kind.slow { "PARALLEL_HEAVY" } else { "PARALLEL_CHEAP" }, each(&|k| format!("a{k}._d, a{k}._o, ")));
    s += &each(&|k| format!("        x{k}, p{k} = a{k}._d, a{k}._o\n"));
    s + &format!("        parallel for i in range(q, q + n):\n            j = i - q\n{}    return a0\n", element("            ").replace("t[q + j]", "t[i]"))
}

/// `t[key] = EXPRESSION`, row after row into its place, when the arrays of the expression are the same part of t or other lists. `plain` is the function that makes
/// a new array of the expression; the arrays and numbers are the same ones as there.
fn storing(id: usize, root: &Node, place: &[usize], args: &[Arg], kind: Kind, plain: &str) -> String {
    let mut w = Writer::new(root, place, args);
    let all = w.arrays();
    w.value(root, kind.z, &mut vec![]);
    let (given, numbers) = w.given();
    let each = |f: &dyn Fn(usize) -> String| all.iter().map(|k| f(*k)).collect::<String>();
    let names = (0..args.len()).map(|k| format!("a{k}")).collect::<Vec<_>>().join(", ");
    let mut shapes = vec![];
    let full = w.shape(root, &mut shapes);
    let mut s = format!("def _fuse_{id}(to, key, {names}):\n");
    shapes.iter().for_each(|x| s += &format!("    {x}\n"));
    s += &format!("    full = {full}\n    t = to[key]\n    n = count(full)\n    if full == t.shape and (n < {} or not plain(t)){}:\n", if kind.slow { "PARALLEL_HEAVY" } else { "PARALLEL_CHEAP" }, each(&|k| format!(" and by_rows(a{k}) and apart(a{k}, t)")));
    s += "        w = Walk(ints(full))\n        l = leaf(t, full, w)\n        if l.direct:\n";
    start(kind.z, args).lines().chain(numbers.lines()).for_each(|x| s += &format!("            {}\n", x.trim_start()));
    s += &each(&|k| format!("            l{k} = leaf(a{k}, full, w)\n"));
    s += &format!("            while w.more():\n                l.step(w)\n{}", each(&|k| format!("                l{k}.step(w)\n")));
    s += &format!("                {}(t._d, l.q, {}{given}one, w.n)\n            return\n", plain.replace("_fuse_", "_fuse_row_"), each(&|k| format!("l{k}.y, l{k}.q, ")));
    s + &format!("    to[key] = {plain}({names})\n")
}
