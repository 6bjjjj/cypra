//! From the typed tree to the small tree of kir.rs: takes structs apart, puts functions in where they are called, names everything that comes
//! from outside of the loop, and refuses what a graphics card cannot do.
use super::kir::*;
use super::tables::{Name, Tables};
use crate::ast::{BinOp, ClassKind, CmpOp};
use crate::cgen::walk as tree;
use crate::check::{bx, te, Checker};
use crate::diag::{err, Error, Res, Span};
use crate::tast::*;
use crate::types::{Ty, TyK, BOOL, NEVER, STR, UNIT};
use std::collections::{HashMap, HashSet};
use std::rc::Rc;

/// A value while a loop is translated
#[derive(Clone, Debug)]
pub enum Val {
    Unit,
    Num(E),
    /// Struct or tuple; an optional is (has a value, the value)
    Parts(Vec<Val>),
    /// Something on the processor that stays the same during the loop: a list, an object, a struct with lists in it
    Host(Rc<Host>),
    /// List of a fixed length
    Local(Arr),
    /// Function with the variables it has captured
    Func(Vec<Loc>),
}
#[derive(Debug)]
pub struct Host {
    pub e: TE,
    pub key: String,
}
#[derive(Clone, Debug)]
pub struct Arr {
    pub len: u32,
    pub elem: Ty,
    /// Of every number of an element: the array that holds it
    pub parts: Box<Loc>,
}
/// A place
#[derive(Clone, Debug)]
pub enum Loc {
    /// Nothing has been assigned so far
    New,
    Reg(Reg),
    Elem(Reg, E),
    Buf(usize, Rc<Place>, usize),
    Parts(Vec<Loc>),
    /// A value: it cannot be assigned
    Val(Val),
}

enum Shape {
    Unit,
    Num(KT),
    Parts(Vec<Ty>),
    Maybe(Ty),
    /// Only a reference to something on the processor
    Ref,
}

/// How a piece of the program ends
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Flow {
    Falls,
    /// Never reaches the next statement, on the card neither
    Jumps,
    /// Has returned from an inserted function: what follows must be skipped
    Returns,
    Maybe,
}
impl Flow {
    fn or(self, o: Flow) -> Flow {
        use Flow::*;
        match (self, o) {
            (Maybe, _) | (_, Maybe) | (Returns, Falls) | (Falls, Returns) => Maybe,
            (Returns, _) | (_, Returns) => Returns,
            (Jumps, Jumps) => Jumps,
            _ => Falls,
        }
    }
}

/// A function that is being put in
struct Act {
    locals: Rc<Vec<Local>>,
    env: HashMap<LocalId, Loc>,
    /// Which variables have a value, where that is only known when the program runs
    set: HashMap<LocalId, Reg>,
    me: Vec<Loc>,
    ret_ty: Ty,
    ret: Loc,
    /// Its only `return` is the last statement: the value itself
    value: Option<Val>,
    direct: bool,
    done: Option<Reg>,
    loops: u32,
    returned: bool,
    /// For loops with `else`: set by `break`
    broke: Vec<Option<Reg>>,
}

pub struct Lower<'a> {
    pub c: &'a mut Checker,
    pub k: Kernel,
    out: Vec<KS>,
    acts: Vec<Act>,
    words: HashMap<String, usize>,
    bufs: HashMap<String, usize>,
    /// Variables of the compiler that are assigned once, before they are used
    fixed: HashSet<Reg>,
    stack: Vec<InstId>,
    size: usize,
    /// Which local variables a function changes
    changed: HashMap<InstId, Rc<HashSet<LocalId>>>,
    /// Lists of constants, and those that have become a part of the shader; None: that was not possible
    pub tables: Tables,
    made: HashMap<Name, Option<Val>>,
}

fn no(sp: Span, what: impl Into<String>) -> Error {
    Error::new(sp, what)
}
fn refuse<T>(sp: Span, what: impl Into<String>, hint: &str) -> Res<T> {
    Err(no(sp, what).hint(hint))
}

/// Functions of C that have a counterpart on the card
const MATH: &[&str] = &[
    "sqrt", "sin", "cos", "tan", "asin", "acos", "atan", "atan2", "sinh", "cosh", "tanh", "asinh", "acosh", "atanh", "exp", "exp2", "expm1", "log", "log2", "log10", "log1p",
    "pow", "floor", "ceil", "trunc", "rint", "round", "fabs", "fmod", "hypot", "cbrt", "copysign", "fmin", "fmax", "fma",
];
/// Those that raise in `math` when the argument is outside of their domain
const CHECKED: &[(&str, &str)] = &[("sqrt", "sqrt!"), ("asin", "asin!"), ("acos", "acos!"), ("log2", "log2!"), ("log10", "log10!"), ("log1p", "log1p!"), ("fmod", "fmod!")];
/// Their result is exact when it is calculated with f32 and the arguments are f32
const EXACT: &[&str] = &["floor", "ceil", "trunc", "rint", "round", "fabs", "copysign", "fmin", "fmax", "min", "max", "abs"];

impl<'a> Lower<'a> {
    pub fn new(c: &'a mut Checker, name: String, sp: Span, stage: Stage, opt: Options) -> Lower<'a> {
        Lower {
            c,
            k: Kernel { name, sp, stage, opt, regs: vec![], bufs: vec![], words: vec![], sums: vec![], axes: vec![], body: vec![], decl: vec![], textures: vec![], spread: HashSet::new(), whole: HashSet::new() },
            out: vec![], acts: vec![], words: HashMap::new(), bufs: HashMap::new(), fixed: HashSet::new(), stack: vec![], size: 0, changed: HashMap::new(), tables: Default::default(), made: HashMap::new(),
        }
    }

    // ---------------------------------------------------------------- types

    fn shape(&mut self, t: Ty) -> Res<Shape> {
        Ok(match self.c.t.k(t).clone() {
            TyK::Unit | TyK::Never => Shape::Unit,
            TyK::Int(k) => Shape::Num(KT::Int(k)),
            TyK::F64 => Shape::Num(KT::F64),
            TyK::F32 => Shape::Num(KT::F32),
            TyK::Bool => Shape::Num(KT::Bool),
            TyK::Tuple(v) => Shape::Parts(v),
            // the type of a None that never is anything else
            TyK::Opt(x) if matches!(self.c.t.k(x), TyK::Ptr) => Shape::Unit,
            TyK::Opt(x) => if matches!(self.shape(x)?, Shape::Ref) { Shape::Ref } else { Shape::Maybe(x) },
            TyK::Adt(d, _) => match self.c.class_def(d).kind {
                ClassKind::Struct => {
                    let i = self.c.class_inst(t)?;
                    Shape::Parts(self.c.class_insts[i].fields.iter().map(|f| f.ty).collect())
                }
                ClassKind::Enum if self.c.class_def(d).variants.iter().all(|v| v.fields.is_empty()) => Shape::Num(I32),
                _ => Shape::Ref,
            },
            _ => Shape::Ref,
        })
    }

    /// The types of the parts of a struct or tuple
    pub fn parts_of(&mut self, t: Ty) -> Res<Option<Vec<Ty>>> {
        Ok(if let Shape::Parts(v) = self.shape(t)? { Some(v) } else { None })
    }

    /// Size, alignment and numbers of a value in the memory of the program, as the C compiler lays it out. None when it holds references.
    pub fn layout(&mut self, t: Ty) -> Res<Option<(u32, u32, Vec<Leaf>)>> {
        let parts = match self.shape(t)? {
            Shape::Num(k) => return Ok(Some((k.size(), k.size(), vec![Leaf { at: 0, t: k }]))),
            Shape::Parts(v) => v.into_iter().map(Some).collect::<Vec<_>>(),
            Shape::Maybe(x) => vec![None, Some(x)],
            Shape::Unit | Shape::Ref => return Ok(None),
        };
        let (mut at, mut align, mut leaves) = (0, 1, vec![]);
        for p in parts {
            let one = match p {
                None => Some((1, 1, vec![Leaf { at: 0, t: KT::Bool }])),
                Some(t) => self.layout(t)?,
            };
            let Some((size, al, inner)) = one else { return Ok(None) };
            at = (at + al - 1) / al * al;
            leaves.extend(inner.into_iter().map(|l| Leaf { at: l.at + at, t: l.t }));
            at += size;
            align = align.max(al);
        }
        let size = ((at + align - 1) / align * align).max(1);
        Ok(Some((size, align, leaves)))
    }

    // ---------------------------------------------------------------- variables

    pub fn push(&mut self, s: KS) {
        self.out.push(s);
    }
    fn act(&mut self) -> &mut Act {
        self.acts.last_mut().expect("inside of a function")
    }
    pub fn reg(&mut self, t: KT, name: &str) -> Reg {
        self.k.regs.push(RegInfo { t, name: name.to_string(), len: 0, single: false, table: None });
        self.k.regs.len() - 1
    }
    /// Can the expression be used again later? Then it is always the same number.
    fn lasting(&self, e: &E) -> bool {
        match &e.k {
            KX::Int(_) | KX::Float(_) | KX::Bool(_) | KX::Word(_) | KX::Len(_) => true,
            KX::Reg(r) => self.fixed.contains(r),
            KX::Neg(a) | KX::Num(a) => a.is_const(),
            _ => false,
        }
    }
    /// The number in a variable of its own, unless it is one that never changes
    fn keep_num(&mut self, e: E) -> E {
        if self.lasting(&e) {
            return e;
        }
        let r = self.reg(e.t, "");
        self.fixed.insert(r);
        let (t, sp) = (e.t, e.sp);
        self.out.push(KS::Set(r, e));
        ke(KX::Reg(r), t, sp)
    }
    pub fn keep(&mut self, v: Val) -> Val {
        match v {
            Val::Num(e) => Val::Num(self.keep_num(e)),
            Val::Parts(p) => Val::Parts(p.into_iter().map(|x| self.keep(x)).collect()),
            v => v,
        }
    }
    fn fresh(&mut self, t: Ty, name: &str) -> Res<Loc> {
        Ok(match self.shape(t)? {
            Shape::Unit => Loc::Val(Val::Unit),
            Shape::Num(k) => Loc::Reg(self.reg(k, name)),
            Shape::Parts(v) => Loc::Parts(v.into_iter().enumerate().map(|(i, t)| self.fresh(t, &format!("{name}.{i}"))).collect::<Res<_>>()?),
            Shape::Maybe(x) => {
                let has = Loc::Reg(self.reg(KT::Bool, &format!("{name}.has")));
                Loc::Parts(vec![has, self.fresh(x, name)?])
            }
            Shape::Ref => Loc::New,
        })
    }
    fn zero(&mut self, t: Ty, sp: Span) -> Res<Val> {
        Ok(match self.shape(t)? {
            Shape::Unit => Val::Unit,
            Shape::Num(KT::Bool) => Val::Num(yes(false, sp)),
            Shape::Num(k) if k.is_float() => Val::Num(ke(KX::Float(0.0), k, sp)),
            Shape::Num(k) => Val::Num(int(0, k, sp)),
            Shape::Parts(v) => Val::Parts(v.into_iter().map(|t| self.zero(t, sp)).collect::<Res<_>>()?),
            Shape::Maybe(x) => Val::Parts(vec![Val::Num(yes(false, sp)), self.zero(x, sp)?]),
            Shape::Ref => return Err(self.no_ref(t, sp)),
        })
    }
    fn no_ref(&mut self, t: Ty, sp: Span) -> Error {
        let shown = self.c.t.show(t);
        match self.c.t.k(t) {
            TyK::Str | TyK::CStr => no(sp, "text does not exist on the graphics card").hint("use numbers in the loop, and make the text from them afterwards"),
            TyK::List(_) => no(sp, format!("a {shown} cannot be made or chosen inside of a loop on the graphics card")).hint("lists that the loop makes need a fixed length: [0.0] * 8"),
            TyK::Dict(..) | TyK::Set(_) => no(sp, format!("a {shown} cannot be used on the graphics card")).hint("put the data into lists of numbers or structs first"),
            TyK::Fn(..) | TyK::Item(_) => no(sp, "a function value cannot be used on the graphics card").hint("call the function by its name"),
            _ => no(sp, format!("a value of type {shown} cannot be used on the graphics card")).hint("numbers, structs, tuples and lists of them can"),
        }
    }

    fn load(&mut self, l: &Loc, sp: Span) -> Res<Val> {
        Ok(match l {
            Loc::New => return err(sp, "this has no value on the graphics card yet"),
            Loc::Reg(r) => Val::Num(ke(KX::Reg(*r), self.k.regs[*r].t, sp)),
            Loc::Elem(r, i) => Val::Num(ke(KX::Elem(*r, i.clone()), self.k.regs[*r].t, sp)),
            Loc::Buf(b, p, leaf) => Val::Num(ke(KX::Load(*b, p.clone(), *leaf), self.k.bufs[*b].leaves[*leaf].t, sp)),
            Loc::Parts(v) => Val::Parts(v.iter().map(|x| self.load(x, sp)).collect::<Res<_>>()?),
            Loc::Val(v) => v.clone(),
        })
    }
    fn store(&mut self, l: &mut Loc, v: Val, t: Ty, sp: Span) -> Res<()> {
        // a struct from outside is copied number by number
        let v = if matches!((&*l, &v), (Loc::Parts(_), Val::Host(_))) { self.open(v, t, sp)? } else { v };
        match (l, v) {
            (Loc::Reg(r), Val::Num(e)) => self.out.push(KS::Set(*r, e)),
            (Loc::Elem(r, i), Val::Num(e)) => self.out.push(KS::SetElem(*r, i.clone(), e)),
            (Loc::Buf(b, p, leaf), Val::Num(e)) => self.out.push(KS::Store(*b, p.clone(), *leaf, e)),
            (Loc::Parts(ls), Val::Parts(vs)) => {
                let ts = match self.shape(t)? {
                    Shape::Parts(ts) => ts,
                    Shape::Maybe(x) => vec![BOOL, x],
                    _ => return Err(self.no_ref(t, sp)),
                };
                // a, b = b, a of one struct: read everything before the first store
                let vs = if ls.len() > 1 { vs.into_iter().map(|v| if self.reads_places(&v, ls) { self.keep(v) } else { v }).collect() } else { vs };
                for ((l, v), t) in ls.iter_mut().zip(vs).zip(ts) {
                    self.store(l, v, t, sp)?;
                }
            }
            (l @ Loc::New, v) => *l = Loc::Val(v),
            (Loc::Val(Val::Unit), _) => {}
            (Loc::Val(Val::Host(a)), Val::Host(b)) if a.key == b.key => {}
            (Loc::Val(Val::Host(_) | Val::Local(_) | Val::Func(_)), _) => {
                return refuse(sp, format!("on the graphics card a variable cannot stand for one {} first and for another one later", self.c.t.show(t)), "use two variables, or choose before the loop");
            }
            _ => return err(sp, "this cannot be assigned on the graphics card"),
        }
        Ok(())
    }
    /// Does the value read one of these variables?
    fn reads_places(&self, v: &Val, ls: &[Loc]) -> bool {
        fn regs(l: &Loc, out: &mut HashSet<Reg>, bufs: &mut HashSet<usize>) {
            match l {
                Loc::Reg(r) | Loc::Elem(r, _) => {
                    out.insert(*r);
                }
                Loc::Buf(b, ..) => {
                    bufs.insert(*b);
                }
                Loc::Parts(v) => v.iter().for_each(|x| regs(x, out, bufs)),
                _ => {}
            }
        }
        let (mut r, mut b) = Default::default();
        ls.iter().for_each(|l| regs(l, &mut r, &mut b));
        reads(v, &r, &b)
    }

    // ---------------------------------------------------------------- things from outside of the loop

    pub fn word(&mut self, key: String, from: Source, t: KT, name: &str, sp: Span) -> E {
        let n = match self.words.get(&key) {
            Some(n) => *n,
            None => {
                self.k.words.push(Word { from, t, name: name.to_string() });
                self.words.insert(key, self.k.words.len() - 1);
                self.k.words.len() - 1
            }
        };
        ke(KX::Word(n), t, sp)
    }
    /// The value of an expression that the processor evaluates before the loop
    fn host(&mut self, e: TE, key: String, sp: Span) -> Res<Val> {
        let name = host_name(self.c, self.acts.first().map(|a| a.locals.clone()), &e);
        Ok(match self.shape(e.ty)? {
            Shape::Unit => Val::Unit,
            Shape::Num(_) if self.k.stage != Stage::Loop => {
                let what = if name.is_empty() { "this value".to_string() } else { format!("the variable '{name}'") };
                return refuse(sp, format!("a shader cannot see {what} of the program"), "make it a parameter: it becomes a uniform; numbers that never change can be constants of the module");
            }
            Shape::Num(t) => Val::Num(self.word(key, Source::Value(e), t, &name, sp)),
            _ => Val::Host(Rc::new(Host { e, key })),
        })
    }
    /// A struct, tuple or optional from outside, taken apart
    fn open(&mut self, v: Val, t: Ty, sp: Span) -> Res<Val> {
        let Val::Host(h) = &v else { return Ok(v) };
        let h = h.clone();
        match self.shape(t)? {
            Shape::Parts(ts) => {
                let tuple = matches!(self.c.t.k(t), TyK::Tuple(_));
                let mut out = vec![];
                for (i, ft) in ts.into_iter().enumerate() {
                    let k = if tuple { TX::TupleGet(bx(h.e.clone()), i as u32) } else { TX::Field(bx(h.e.clone()), i as u32, false) };
                    let p = self.host(te(k, ft, h.e.sp), format!("{}.{i}", h.key), sp)?;
                    out.push(self.open(p, ft, sp)?);
                }
                Ok(Val::Parts(out))
            }
            Shape::Maybe(x) => {
                let has = self.word(format!("{}?", h.key), Source::Has(h.e.clone()), KT::Bool, "", sp);
                let inner = self.host(te(TX::Unwrap(bx(h.e.clone()), false), x, h.e.sp), format!("{}!", h.key), sp)?;
                Ok(Val::Parts(vec![Val::Num(has), self.open(inner, x, sp)?]))
            }
            _ => Ok(v),
        }
    }
    fn buffer(&mut self, h: &Rc<Host>, elem: Ty, array: bool, sp: Span) -> Res<usize> {
        if let Some(b) = self.bufs.get(&h.key) {
            return Ok(*b);
        }
        let Some((size, _, leaves)) = self.layout(elem)? else {
            let shown = self.c.t.show(h.e.ty);
            let e = no(sp, format!("a {shown} cannot be used on the graphics card: its elements must be numbers, or structs and tuples of numbers"));
            return Err(match self.c.t.k(elem) {
                TyK::List(_) => e.hint("make one array of the rows: a = gpu.array(rows), then a[y, x]; or use one list with the index y * width + x"),
                TyK::Str => e.hint("text stays on the processor"),
                TyK::Adt(..) if self.c.kind_of(elem) == Some(ClassKind::Class) => e.hint("make the class a struct: its values are then stored in the list itself"),
                _ => e,
            });
        };
        let name = host_name(self.c, self.acts.first().map(|a| a.locals.clone()), &h.e);
        self.k.bufs.push(Buf { name, host: h.e.clone(), array, elem, size, leaves });
        self.bufs.insert(h.key.clone(), self.k.bufs.len() - 1);
        Ok(self.k.bufs.len() - 1)
    }
    fn place_of(&mut self, buf: usize, at: &Rc<Place>, t: Ty, leaf: &mut usize) -> Res<Loc> {
        let mut next = |_: &mut Self| {
            *leaf += 1;
            Loc::Buf(buf, at.clone(), *leaf - 1)
        };
        Ok(match self.shape(t)? {
            Shape::Num(_) => next(self),
            Shape::Parts(v) => Loc::Parts(v.into_iter().map(|t| self.place_of(buf, at, t, leaf)).collect::<Res<_>>()?),
            Shape::Maybe(x) => {
                let has = next(self);
                Loc::Parts(vec![has, self.place_of(buf, at, x, leaf)?])
            }
            _ => Loc::Val(Val::Unit),
        })
    }

    // ---------------------------------------------------------------- places

    /// `a.__elements__()` of an array of the module gpu: the array
    fn array_of<'t>(&self, e: &'t TE) -> Option<&'t TE> {
        match &e.k {
            TX::Call(i, a) if self.is_lib(*i, "gpu", "__elements__") => a.first(),
            _ => None,
        }
    }
    /// Is it this function of a module of the library?
    fn is_lib(&self, i: InstId, module: &str, name: &str) -> bool {
        let x = &self.c.insts[i as usize];
        x.def.name == name && self.c.modules[x.module].is_std && self.c.modules[x.module].name == module
    }

    fn element(&mut self, b: &TE, i: &TE, sp: Span) -> Res<Loc> {
        if let Some(a) = self.array_of(b) {
            let v = self.val(a)?;
            let Val::Host(h) = v else { return refuse(sp, "an array cannot be made inside of a loop on the graphics card", "make it before the loop") };
            return self.array_element(&h, i, sp);
        }
        let bv = self.val(b)?;
        match bv {
            Val::Host(h) => {
                let TyK::List(t) = *self.c.t.k(b.ty) else {
                    return Err(match self.c.t.k(b.ty) {
                        TyK::Str => no(sp, "text does not exist on the graphics card").hint("a list of the character codes does: [ord(c) for c in text]"),
                        TyK::Dict(..) => no(sp, "a dict cannot be used on the graphics card").hint("put the data into a list whose index is the key, or into two sorted lists"),
                        _ => no(sp, format!("a value of type {} cannot be indexed on the graphics card", self.c.t.show(b.ty))),
                    });
                };
                let buf = self.buffer(&h, t, false, sp)?;
                let at = self.num(i)?;
                let at = self.keep_num(at);
                let at = Rc::new(Place { index: vec![at], dims: vec![], sp });
                self.place_of(buf, &at, t, &mut 0)
            }
            Val::Local(a) => {
                let at = self.num(i)?;
                let at = self.keep_num(at);
                Ok(self.local_element(&a.parts, &at))
            }
            _ => err(sp, "this cannot be indexed on the graphics card"),
        }
    }
    fn local_element(&self, l: &Loc, at: &E) -> Loc {
        match l {
            Loc::Reg(r) => Loc::Elem(*r, at.clone()),
            Loc::Parts(v) => Loc::Parts(v.iter().map(|x| self.local_element(x, at)).collect()),
            l => l.clone(),
        }
    }
    /// Element of an array: `i` is the call of its method __place__ with the index, or a plain number
    fn array_element(&mut self, h: &Rc<Host>, i: &TE, sp: Span) -> Res<Loc> {
        let TyK::Adt(_, args) = self.c.t.k(h.e.ty).clone() else { unreachable!("an array") };
        let (t, shape) = (args[0], args[1]);
        let buf = self.buffer(h, t, true, sp)?;
        let TyK::Tuple(sizes) = self.c.t.k(shape).clone() else { return err(sp, "an array on the graphics card needs one to three dimensions") };
        let i = if let TX::Op("gpu.look" | "gpu.touch", v) = &i.k { &v[1] } else { i };
        let index = match &i.k {
            TX::Call(f, a) if self.is_lib(*f, "gpu", "__place__") => match self.c.t.k(a[1].ty) {
                TyK::Tuple(v) => {
                    let n = v.len();
                    let v = self.val(&a[1])?;
                    let Val::Parts(p) = self.keep(v) else { return err(sp, "this index cannot be used on the graphics card") };
                    if n != sizes.len() {
                        return err(sp, format!("this array has {} dimension(s), but the index has {n}", sizes.len()));
                    }
                    p.into_iter().map(|x| if let Val::Num(e) = x { e } else { unreachable!("a number") }).collect()
                }
                _ => {
                    let e = self.num(&a[1])?;
                    vec![self.keep_num(e)]
                }
            },
            _ => {
                let e = self.num(i)?;
                vec![self.keep_num(e)]
            }
        };
        if index.len() != sizes.len() {
            return refuse(sp, format!("an array with {} dimensions needs {} indices on the graphics card", sizes.len(), sizes.len()), "write a[y, x]");
        }
        let dims = self.dims(h, sizes.len(), sp)?;
        let at = Rc::new(Place { index, dims, sp });
        self.place_of(buf, &at, t, &mut 0)
    }
    /// Number of elements of an array with one dimension
    fn array_len(&mut self, h: &Rc<Host>, sp: Span) -> Res<E> {
        let TyK::Adt(_, args) = self.c.t.k(h.e.ty).clone() else { unreachable!("an array") };
        if self.k.stage != Stage::Loop {
            return Ok(ke(KX::Len(self.buffer(h, args[0], true, sp)?), INT, sp));
        }
        if !matches!(self.c.t.k(args[1]), TyK::Tuple(v) if v.len() == 1) {
            return err(sp, "a loop over the elements needs an array with one dimension");
        }
        Ok(self.dims(h, 1, sp)?.remove(0))
    }
    /// The sizes of the dimensions of an array
    fn dims(&mut self, h: &Rc<Host>, n: usize, sp: Span) -> Res<Vec<E>> {
        if self.k.stage != Stage::Loop {
            return Ok(vec![]); // one dimension: the length of the buffer
        }
        let ci = self.c.class_inst(h.e.ty)?;
        let f = self.c.class_insts[ci].fields.iter().position(|f| f.name == "shape").expect("the shape of an array");
        let st = self.c.class_insts[ci].fields[f].ty;
        let whole = te(TX::Field(bx(h.e.clone()), f as u32, false), st, sp);
        (0..n).map(|d| match self.host(te(TX::TupleGet(bx(whole.clone()), d as u32), crate::types::INT, sp), format!("{}.{f}.{d}", h.key), sp)? {
            Val::Num(e) => Ok(e),
            _ => unreachable!("a number"),
        }).collect()
    }

    fn part(&mut self, l: Loc, i: usize, e: &TE, of: Ty) -> Res<Loc> {
        Ok(match l {
            Loc::Parts(mut v) => v.swap_remove(i),
            Loc::Val(Val::Parts(mut v)) => Loc::Val(v.swap_remove(i)),
            Loc::Val(Val::Host(h)) => {
                let k = match &e.k {
                    TX::Field(_, _, late) => TX::Field(bx(h.e.clone()), i as u32, *late),
                    _ => TX::TupleGet(bx(h.e.clone()), i as u32),
                };
                Loc::Val(self.host(te(k, e.ty, h.e.sp), format!("{}.{i}", h.key), e.sp)?)
            }
            _ => return Err(self.no_ref(of, e.sp)),
        })
    }

    fn loc(&mut self, e: &TE) -> Res<Loc> {
        let sp = e.sp;
        match &e.k {
            TX::Local(l) => {
                if let Some(x) = self.act().env.get(l) {
                    return Ok(x.clone());
                }
                if self.acts.len() > 1 {
                    // its first assignment comes later, or never: the checker has asked for a test at run time
                    let (t, name) = (e.ty, self.act().locals[*l as usize].name.clone());
                    let x = self.fresh(t, &name)?;
                    self.act().env.insert(*l, x.clone());
                    return Ok(x);
                }
                if let Some(v) = self.table(Name::Local(self.stack[0], *l), e.ty)? {
                    return Ok(Loc::Val(v));
                }
                Ok(Loc::Val(self.host(e.clone(), format!("v{l}"), sp)?))
            }
            TX::Global { id, .. } => {
                if let Some(v) = self.table(Name::Global(*id), e.ty)? {
                    return Ok(Loc::Val(v));
                }
                // SUN = normalize(vec3(1, 2, 3)): a drawing shader calculates it itself, a loop gets it from the program unless it is a plain number
                let plain = |e: &TE| matches!(&e.k, TX::Int(_) | TX::Float(_) | TX::Bool(_)) || matches!(&e.k, TX::Neg(x) | TX::Num(x) if matches!(x.k, TX::Int(_) | TX::Float(_)));
                let tables = self.tables.clone();
                if let Some(x) = tables.values.get(id).filter(|x| self.k.stage != Stage::Loop && !matches!(self.c.t.k(x.ty), TyK::List(_)) || plain(x)) {
                    let mark = self.out.len();
                    match self.val(x) {
                        Ok(v) => return Ok(Loc::Val(v)),
                        Err(_) => self.out.truncate(mark),
                    }
                }
                Ok(Loc::Val(self.host(e.clone(), format!("g{id}"), sp)?))
            }
            TX::Field(b, i, _) => {
                let l = self.loc(b)?;
                self.part(l, *i as usize, e, b.ty)
            }
            TX::TupleGet(b, i) => {
                let l = self.loc(b)?;
                self.part(l, *i as usize, e, b.ty)
            }
            TX::Index(b, i) => self.element(b, i, sp),
            TX::Unwrap(b, check) => {
                let l = self.loc(b)?;
                if let Loc::Val(Val::Host(h)) = &l {
                    if matches!(self.shape(b.ty)?, Shape::Ref) {
                        let v = self.host(te(TX::Unwrap(bx(h.e.clone()), *check), e.ty, sp), format!("{}!", h.key), sp)?;
                        return Ok(Loc::Val(v));
                    }
                }
                let l = match l {
                    Loc::Val(v @ Val::Host(_)) => Loc::Val(self.open(v, b.ty, sp)?),
                    l => l,
                };
                let (has, inner) = match l {
                    Loc::Parts(mut v) => {
                        let inner = v.pop().unwrap();
                        (self.load(&v[0], sp)?, inner)
                    }
                    Loc::Val(Val::Parts(mut v)) => {
                        let inner = v.pop().unwrap();
                        (v.pop().unwrap(), Loc::Val(inner))
                    }
                    _ => return Err(self.no_ref(b.ty, sp)),
                };
                if let (true, Val::Num(has)) = (*check, has) {
                    self.fail_unless(has, Fault::NoValue, sp);
                }
                Ok(inner)
            }
            TX::Cast(b, _) => self.loc(b),
            TX::Block(s, r) => {
                self.straight(s)?;
                self.loc(r)
            }
            TX::Op("local.checked", v) => {
                let TX::Local(l) = v[0].k else { unreachable!("a local variable") };
                let l0 = self.loc(&v[0])?;
                let r = self.set_flag(l, sp);
                let name = self.act().locals[l as usize].name.clone();
                self.fail_unless(ke(KX::Reg(r), KT::Bool, sp), Fault::Unassigned(name), sp);
                Ok(l0)
            }
            _ => Ok(Loc::Val(self.val_of(e)?)),
        }
    }
    /// The variable that tells whether local variable `l` has been assigned
    fn set_flag(&mut self, l: LocalId, sp: Span) -> Reg {
        if let Some(r) = self.act().set.get(&l) {
            return *r;
        }
        let r = self.reg(KT::Bool, "set");
        self.act().set.insert(l, r);
        let _ = sp;
        r
    }
    fn fail_unless(&mut self, c: E, f: Fault, sp: Span) {
        if let KX::Bool(true) = c.k {
            return;
        }
        self.out.push(KS::If(not(c), vec![KS::Fail(f, sp), KS::Stop], vec![]));
    }

    fn set_local(&mut self, l: LocalId, v: Val, sp: Span) -> Res<()> {
        let (t, name, flag) = {
            let x = &self.act().locals[l as usize];
            (x.ty, x.name.clone(), x.flag)
        };
        let mut place = match self.act().env.remove(&l) {
            Some(p) => p,
            None if self.is_plain(&v) || matches!(v, Val::Parts(_)) => self.fresh(t, &name)?,
            None => Loc::New,
        };
        let r = self.store(&mut place, v, t, sp);
        self.act().env.insert(l, place);
        r?;
        if flag {
            let r = self.set_flag(l, sp);
            self.out.push(KS::Set(r, yes(true, sp)));
        }
        Ok(())
    }
    fn is_plain(&self, v: &Val) -> bool {
        match v {
            Val::Num(_) => true,
            Val::Parts(p) => p.iter().all(|x| self.is_plain(x)),
            Val::Host(h) => matches!(self.c.t.k(h.e.ty), TyK::Tuple(_) | TyK::Opt(_)) || self.c.kind_of(h.e.ty) == Some(ClassKind::Struct),
            _ => false,
        }
    }

    // ---------------------------------------------------------------- values

    pub fn val(&mut self, e: &TE) -> Res<Val> {
        let l = self.loc(e)?;
        self.load(&l, e.sp)
    }
    fn num(&mut self, e: &TE) -> Res<E> {
        match self.val(e)? {
            Val::Num(x) => Ok(x),
            _ => Err(self.no_ref(e.ty, e.sp)),
        }
    }
    /// Several values, from left to right. What a later one changes is read before that.
    fn vals(&mut self, es: &[&TE]) -> Res<Vec<Val>> {
        let mut got: Vec<(Val, usize)> = vec![];
        for e in es {
            let v = self.val(e)?;
            got.push((v, self.out.len()));
        }
        Ok(self.held(got))
    }
    fn held(&mut self, got: Vec<(Val, usize)>) -> Vec<Val> {
        let mut out: Vec<Val> = vec![];
        for (v, mark) in got.into_iter().rev() {
            if mark < self.out.len() {
                let (mut regs, mut bufs) = (HashSet::new(), HashSet::new());
                walk(&self.out[mark..], &mut |s| match s {
                    KS::Set(r, _) | KS::SetElem(r, ..) | KS::Fetch(r, ..) => {
                        regs.insert(*r);
                        if let KS::Fetch(_, b, ..) = s {
                            bufs.insert(*b);
                        }
                    }
                    KS::Told(r, b, _) => {
                        regs.insert(*r);
                        bufs.insert(*b);
                    }
                    KS::Store(b, ..) | KS::Aug(b, ..) | KS::Tell(b, ..) => {
                        bufs.insert(*b);
                    }
                    _ => {}
                }, &mut |_| {});
                if reads(&v, &regs, &bufs) {
                    let later = self.out.split_off(mark);
                    let v = self.keep(v);
                    self.out.extend(later);
                    out.push(v);
                    continue;
                }
            }
            out.push(v);
        }
        out.reverse();
        out
    }
    fn nums(&mut self, es: &[&TE]) -> Res<Vec<E>> {
        let v = self.vals(es)?;
        v.into_iter().zip(es).map(|(v, e)| match v {
            Val::Num(x) => Ok(x),
            _ => Err(self.no_ref(e.ty, e.sp)),
        }).collect()
    }
    fn kt(&mut self, t: Ty, sp: Span) -> Res<KT> {
        match self.shape(t)? {
            Shape::Num(k) => Ok(k),
            _ => Err(self.no_ref(t, sp)),
        }
    }

    /// Statements in a block of their own
    fn sub(&mut self, b: &[TS]) -> Res<(Vec<KS>, Flow)> {
        let saved = std::mem::take(&mut self.out);
        let r = self.block(b);
        let mine = std::mem::replace(&mut self.out, saved);
        Ok((mine, r?))
    }
    fn sub_val(&mut self, e: &TE) -> Res<(Vec<KS>, Val)> {
        let saved = std::mem::take(&mut self.out);
        let r = self.val(e);
        let mine = std::mem::replace(&mut self.out, saved);
        Ok((mine, r?))
    }
    /// Statements inside of an expression
    fn straight(&mut self, b: &[TS]) -> Res<()> {
        for s in b {
            if !matches!(self.stmt(s)?, Flow::Falls | Flow::Jumps) {
                return err(s.sp, "this 'return' inside of an expression cannot be translated for the graphics card");
            }
        }
        Ok(())
    }

    /// One of two values, of which only one is calculated
    fn choose(&mut self, c: E, a: (Vec<KS>, Val), b: (Vec<KS>, Val), t: Ty, sp: Span) -> Res<Val> {
        if let KX::Bool(on) = c.k {
            let (s, v) = if on { a } else { b };
            self.out.extend(s);
            return Ok(v);
        }
        if let (Val::Host(x), Val::Host(y)) = (&a.1, &b.1) {
            if x.key == y.key {
                return Ok(a.1);
            }
        }
        if let (true, true, Val::Num(x), Val::Num(y)) = (a.0.is_empty(), b.0.is_empty(), &a.1, &b.1) {
            return Ok(Val::Num(sel(c, x.clone(), y.clone())));
        }
        if matches!(self.shape(t)?, Shape::Unit) {
            self.out.push(KS::If(c, a.0, b.0));
            return Ok(Val::Unit);
        }
        if matches!(self.shape(t)?, Shape::Ref) {
            return Err(self.no_ref(t, sp));
        }
        let mut r = self.fresh(t, "")?;
        let c = self.keep_num(c);
        let mut sides = vec![];
        for (s, v) in [a, b] {
            let saved = std::mem::replace(&mut self.out, s);
            let done = self.store(&mut r, v, t, sp);
            sides.push(std::mem::replace(&mut self.out, saved));
            done?;
        }
        let other = sides.pop().unwrap();
        self.out.push(KS::If(c, sides.pop().unwrap(), other));
        self.load(&r, sp)
    }

    fn equal(&mut self, a: Val, b: Val, t: Ty, sp: Span) -> Res<E> {
        if let Some(i) = self.c.dunders.get(&(self.c.t.sh(t), "__eq__")).copied() {
            return match self.inline(i, vec![Loc::Val(a), Loc::Val(b)], vec![], sp)?.0 {
                Val::Num(e) => Ok(e),
                _ => err(sp, "this comparison cannot be translated for the graphics card"),
            };
        }
        let ts = match self.shape(t)? {
            Shape::Num(_) => {
                let (Val::Num(x), Val::Num(y)) = (a, b) else { unreachable!("numbers") };
                return Ok(cmp(CmpOp::Eq, x, y, sp));
            }
            Shape::Unit => return Ok(yes(true, sp)),
            Shape::Parts(ts) => ts,
            Shape::Maybe(x) => {
                let (Val::Parts(p), Val::Parts(q)) = (self.open(a, t, sp)?, self.open(b, t, sp)?) else { return Err(self.no_ref(t, sp)) };
                let (Val::Num(h), Val::Num(g)) = (p[0].clone(), q[0].clone()) else { unreachable!("flags") };
                let same = self.equal(p[1].clone(), q[1].clone(), x, sp)?;
                return Ok(and(cmp(CmpOp::Eq, h.clone(), g, sp), or(not(h), same)));
            }
            Shape::Ref => return Err(self.no_ref(t, sp)),
        };
        let (Val::Parts(p), Val::Parts(q)) = (self.open(a, t, sp)?, self.open(b, t, sp)?) else { return Err(self.no_ref(t, sp)) };
        let mut r = yes(true, sp);
        for ((x, y), t) in p.into_iter().zip(q).zip(ts) {
            let one = self.equal(x, y, t, sp)?;
            r = and(r, one);
        }
        Ok(r)
    }
    /// a < b for tuples: the first difference decides
    fn less(&mut self, a: Val, b: Val, t: Ty, sp: Span) -> Res<E> {
        if let Some(i) = self.c.dunders.get(&(self.c.t.sh(t), "__lt__")).copied() {
            return match self.inline(i, vec![Loc::Val(a), Loc::Val(b)], vec![], sp)?.0 {
                Val::Num(e) => Ok(e),
                _ => err(sp, "this comparison cannot be translated for the graphics card"),
            };
        }
        match self.shape(t)? {
            Shape::Num(_) => {
                let (Val::Num(x), Val::Num(y)) = (a, b) else { unreachable!("numbers") };
                Ok(cmp(CmpOp::Lt, x, y, sp))
            }
            Shape::Parts(ts) => {
                let (Val::Parts(p), Val::Parts(q)) = (self.open(a, t, sp)?, self.open(b, t, sp)?) else { return Err(self.no_ref(t, sp)) };
                let mut r = yes(false, sp);
                for ((x, y), t) in p.into_iter().zip(q).zip(ts).rev() {
                    let (x, y) = (self.keep(x), self.keep(y));
                    let (l, s) = (self.less(x.clone(), y.clone(), t, sp)?, self.equal(x, y, t, sp)?);
                    r = or(l, and(s, r));
                }
                Ok(r)
            }
            _ => Err(self.no_ref(t, sp)),
        }
    }

    fn truthy(&mut self, v: Val, t: Ty, sp: Span) -> Res<E> {
        if let Shape::Maybe(x) = self.shape(t)? {
            let Val::Parts(p) = self.open(v, t, sp)? else { return Err(self.no_ref(t, sp)) };
            let Val::Num(has) = p[0].clone() else { unreachable!("a flag") };
            // a struct counts as true
            let inner = if matches!(self.shape(x)?, Shape::Num(_)) { self.truthy(p[1].clone(), x, sp)? } else { yes(true, sp) };
            return Ok(and(has, inner));
        }
        Ok(match v {
            Val::Num(e) => match e.t {
                KT::Bool => e,
                KT::Int(_) => cmp(CmpOp::Ne, e.clone(), int(0, e.t, sp), sp),
                t => cmp(CmpOp::Ne, e, ke(KX::Float(0.0), t, sp), sp),
            },
            Val::Host(h) if matches!(self.c.t.k(h.e.ty), TyK::List(_)) => {
                let n = self.length(Val::Host(h), t, sp)?;
                cmp(CmpOp::Ne, n, int(0, INT, sp), sp)
            }
            Val::Local(a) => yes(a.len > 0, sp),
            Val::Parts(p) => yes(!p.is_empty(), sp),
            _ => yes(true, sp),
        })
    }
    fn length(&mut self, v: Val, t: Ty, sp: Span) -> Res<E> {
        match v {
            Val::Local(a) => Ok(int(a.len as i128, INT, sp)),
            Val::Host(h) => match *self.c.t.k(t) {
                TyK::List(x) => {
                    let b = self.buffer(&h, x, false, sp)?;
                    Ok(ke(KX::Len(b), INT, sp))
                }
                TyK::Str => Ok(match self.host(te(TX::Op("len", vec![h.e.clone()]), crate::types::INT, sp), format!("{}#", h.key), sp)? {
                    Val::Num(e) => e,
                    _ => unreachable!("a number"),
                }),
                _ => Err(self.no_ref(t, sp)),
            },
            _ => Err(self.no_ref(t, sp)),
        }
    }

    fn val_of(&mut self, e: &TE) -> Res<Val> {
        let sp = e.sp;
        self.size += 1;
        if self.size > 400_000 {
            return refuse(sp, "this loop is too large for the graphics card", "split it into several loops");
        }
        Ok(match &e.k {
            TX::Int(v) => {
                let t = self.kt(e.ty, sp)?;
                Val::Num(if t.is_float() { ke(KX::Float(*v as f64), t, sp) } else { int(*v, t, sp) })
            }
            TX::Float(v) => {
                let t = self.kt(e.ty, sp)?;
                Val::Num(ke(KX::Float(if t == KT::F32 { *v as f32 as f64 } else { *v }), t, sp))
            }
            TX::Bool(b) => Val::Num(yes(*b, sp)),
            TX::Str(_) | TX::Bytes(_) | TX::FStr(_) => return Err(self.no_ref(STR, sp)),
            TX::None => match self.shape(e.ty)? {
                Shape::Unit => Val::Unit,
                Shape::Maybe(_) => self.zero(e.ty, sp)?,
                _ => return Err(self.no_ref(e.ty, sp)),
            },
            TX::Num(x) => {
                let (v, t) = (self.num(x)?, self.kt(e.ty, sp)?);
                Val::Num(num(t, v, sp))
            }
            TX::Some(x) => {
                let v = self.val(x)?;
                if matches!(self.shape(e.ty)?, Shape::Ref) {
                    return Ok(v);
                }
                Val::Parts(vec![Val::Num(yes(true, sp)), v])
            }
            TX::IsNone(x) => {
                let v = self.val(x)?;
                match v {
                    Val::Host(h) => {
                        let has = self.word(format!("{}?", h.key), Source::Has(h.e.clone()), KT::Bool, "", sp);
                        Val::Num(not(has))
                    }
                    Val::Parts(p) => {
                        let Val::Num(has) = p[0].clone() else { unreachable!("a flag") };
                        Val::Num(not(has))
                    }
                    v => Val::Num(yes(matches!(v, Val::Unit), sp)),
                }
            }
            TX::Bin(op, a, b) => {
                let t = match self.shape(e.ty)? {
                    Shape::Num(t) => t,
                    _ => return Err(self.no_ref(e.ty, sp)),
                };
                if *op == BinOp::Div && [a, b].iter().all(|x| matches!(&x.k, TX::Num(x) if self.kt(x.ty, sp).is_ok_and(|t| t.is_int() || t == KT::Bool))) {
                    self.k.whole.insert(sp);
                }
                let v = self.nums(&[a, b])?;
                Val::Num(bin(*op, t, v[0].clone(), v[1].clone(), sp))
            }
            TX::Cmp(op, a, b) => {
                let v = self.vals(&[a, b])?;
                let (x, y) = (v[0].clone(), v[1].clone());
                if let (Val::Num(x), Val::Num(y)) = (&x, &y) {
                    return Ok(Val::Num(cmp(if *op == CmpOp::Is { CmpOp::Eq } else { *op }, x.clone(), y.clone(), sp)));
                }
                Val::Num(match op {
                    CmpOp::Eq => self.equal(x, y, a.ty, sp)?,
                    CmpOp::Ne => not(self.equal(x, y, a.ty, sp)?),
                    CmpOp::Lt => self.less(x, y, a.ty, sp)?,
                    CmpOp::Gt => self.less(y, x, a.ty, sp)?,
                    CmpOp::Le => not(self.less(y, x, a.ty, sp)?),
                    CmpOp::Ge => not(self.less(x, y, a.ty, sp)?),
                    _ => return Err(self.no_ref(a.ty, sp)),
                })
            }
            TX::Neg(x) => {
                let v = self.num(x)?;
                Val::Num(match &v.k {
                    KX::Int(i) if v.t.is_int() => int(-i, v.t, sp),
                    KX::Float(f) => ke(KX::Float(-f), v.t, sp),
                    _ => ke(KX::Neg(v.clone()), v.t, sp),
                })
            }
            TX::Inv(x) => {
                let v = self.num(x)?;
                Val::Num(ke(KX::Inv(v.clone()), v.t, sp))
            }
            TX::Not(x) => Val::Num(not(self.num(x)?)),
            TX::And(a, b) | TX::Or(a, b) => {
                let both = matches!(e.k, TX::And(..));
                let x = self.num(a)?;
                let (s, y) = self.sub_val(b)?;
                let Val::Num(y) = y else { return Err(self.no_ref(b.ty, sp)) };
                if s.is_empty() {
                    return Ok(Val::Num(if both { and(x, y) } else { or(x, y) }));
                }
                let r = self.reg(KT::Bool, "");
                self.out.push(KS::Set(r, x));
                let mut s = s;
                s.push(KS::Set(r, y));
                let me = ke(KX::Reg(r), KT::Bool, sp);
                self.out.push(KS::If(if both { me.clone() } else { not(me.clone()) }, s, vec![]));
                Val::Num(me)
            }
            TX::Truthy(x) => {
                let v = self.val(x)?;
                Val::Num(self.truthy(v, x.ty, sp)?)
            }
            TX::Cond(c, a, b) => {
                let c = self.num(c)?;
                if let KX::Bool(on) = c.k {
                    return self.val(if on { a } else { b });
                }
                let (a, b) = (self.sub_val(a)?, self.sub_val(b)?);
                self.choose(c, a, b, e.ty, sp)?
            }
            TX::Coalesce(a, b) => {
                let v = self.val(a)?;
                let Val::Parts(p) = self.open(v, a.ty, sp)? else { return Err(self.no_ref(a.ty, sp)) };
                let p = match self.keep(Val::Parts(p)) {
                    Val::Parts(p) => p,
                    _ => unreachable!("parts"),
                };
                let Val::Num(has) = p[0].clone() else { unreachable!("a flag") };
                let whole = matches!(self.shape(e.ty)?, Shape::Maybe(_));
                let first = if whole { Val::Parts(p) } else { p[1].clone() };
                let other = self.sub_val(b)?;
                self.choose(has, (vec![], first), other, e.ty, sp)?
            }
            TX::List(v) => {
                let TyK::List(t) = *self.c.t.k(e.ty) else { unreachable!("a list") };
                let vs = self.vals(&v.iter().collect::<Vec<_>>())?;
                let a = self.local_list(t, vs.len() as u32, sp)?;
                for (i, x) in vs.into_iter().enumerate() {
                    let mut l = self.local_element(&a.parts, &int(i as i128, INT, sp));
                    self.store(&mut l, x, t, sp)?;
                }
                Val::Local(a)
            }
            TX::Tuple(v) => {
                let vs = self.vals(&v.iter().collect::<Vec<_>>())?;
                Val::Parts(vs)
            }
            TX::Call(i, a) => self.call(*i, a, vec![], sp)?,
            TX::CallItem(i, env, a) => {
                let me = self.val(env)?;
                let me = match (&me, self.c.t.k(env.ty).clone()) {
                    (Val::Host(h), TyK::Item(it)) => {
                        // a function that was made before the loop: its variables come from there
                        let caps: Vec<(Ty, bool, String)> = self.c.items[it as usize].captures.iter().map(|c| (c.ty, c.cell, c.name.clone())).collect();
                        let mut out = vec![];
                        for (k, (t, cell, name)) in caps.into_iter().enumerate() {
                            if cell {
                                return refuse(sp, format!("this function uses the variable '{name}', which is changed somewhere: the graphics card cannot follow it"), "give the value as an argument");
                            }
                            out.push(Loc::Val(self.host(te(TX::EnvGet(bx(h.e.clone()), it, k as u32), t, sp), format!("{}:{k}", h.key), sp)?));
                        }
                        Val::Func(out)
                    }
                    _ => me,
                };
                if self.c.insts[*i as usize].item.is_none() {
                    // a method taken from an object: the object is what was captured
                    let Val::Func(caps) = me else { return Err(self.no_ref(env.ty, sp)) };
                    let mut args = vec![caps[0].clone()];
                    for x in a {
                        let v = self.val(x)?;
                        args.push(Loc::Val(self.keep(v)));
                    }
                    return Ok(self.inline(*i, args, vec![], sp)?.0);
                }
                let caps = match me {
                    Val::Func(caps) => caps,
                    Val::Unit => vec![],
                    _ => return Err(self.no_ref(env.ty, sp)),
                };
                self.call(*i, a, caps, sp)?
            }
            TX::CallVirt(v, a) => {
                let mut impls: Vec<InstId> = self.c.virts[*v as usize].impls.iter().map(|x| x.1).collect();
                impls.dedup();
                let [one] = impls[..] else {
                    return refuse(sp, format!("'{}' is a method with several versions, which the graphics card cannot choose from", self.c.virts[*v as usize].method), "call a plain function, or use a number and 'match'");
                };
                self.call(one, a, vec![], sp)?
            }
            TX::CallFn(..) => return Err(self.no_ref(e.ty, sp).hint("call a named function: a function value cannot be called on the graphics card")),
            TX::CallExtern(i, a) => self.call_c(*i, a, e)?,
            TX::MakeItem(item, v) => {
                let cells: Vec<bool> = self.c.items[*item as usize].captures.iter().map(|c| c.cell).collect();
                let mut caps = vec![];
                for (x, cell) in v.iter().zip(cells) {
                    if let (TX::Local(l), true) = (&x.k, cell) {
                        // a shared variable: the function sees and changes the original
                        let here = self.act().env.get(l).cloned();
                        let loc = match here {
                            Some(p) => p,
                            None => {
                                let (t, name) = (self.act().locals[*l as usize].ty, self.act().locals[*l as usize].name.clone());
                                let p = self.fresh(t, &name)?;
                                self.act().env.insert(*l, p.clone());
                                p
                            }
                        };
                        caps.push(loc);
                    } else {
                        let v = self.val(x)?;
                        caps.push(Loc::Val(self.keep(v)));
                    }
                }
                Val::Func(caps)
            }
            TX::SelfItem => Val::Func(self.act().me.clone()),
            TX::EnvGet(x, _, k) => {
                let Val::Func(caps) = self.val(x)? else { return Err(self.no_ref(x.ty, sp)) };
                let l = caps[*k as usize].clone();
                self.load(&l, sp)?
            }
            TX::New(init, a, _) => {
                if self.c.kind_of(e.ty) != Some(ClassKind::Struct) {
                    return refuse(sp, format!("creating a {} is not possible on the graphics card", self.c.t.show(e.ty)), "make it a struct, whose values need no memory of their own");
                }
                match init {
                    None => {
                        let vs = self.vals(&a.iter().collect::<Vec<_>>())?;
                        Val::Parts(vs)
                    }
                    Some(i) => {
                        let mut args = vec![self.fresh(e.ty, "")?];
                        let vs = self.vals(&a.iter().collect::<Vec<_>>())?;
                        args.extend(vs.into_iter().map(Loc::Val));
                        let (_, me) = self.inline(*i, args, vec![], sp)?;
                        self.load(&me, sp)?
                    }
                }
            }
            TX::Variant(i, v) if v.is_empty() && matches!(self.shape(e.ty)?, Shape::Num(_)) => Val::Num(int(*i as i128, I32, sp)),
            TX::Variant(..) | TX::VariantField(..) => return refuse(sp, "an enum with values inside cannot be used on the graphics card", "use a struct with a number that says which kind it is"),
            TX::VariantIs(x, i) => {
                let v = self.val(x)?;
                let Val::Num(v) = v else { return refuse(sp, "an enum with values inside cannot be used on the graphics card", "use a struct with a number that says which kind it is") };
                Val::Num(cmp(CmpOp::Eq, v, int(*i as i128, I32, sp), sp))
            }
            TX::Slice(..) => return refuse(sp, "a slice makes a new list, which is not possible on the graphics card", "use the indices themselves: for i in range(a, b)"),
            TX::IsInst(..) => return refuse(sp, "the class of an object cannot be asked for on the graphics card", "decide before the loop"),
            TX::Set(_) | TX::Dict(_) => return Err(self.no_ref(e.ty, sp)),
            TX::Walrus(l, x) => {
                let v = self.val(x)?;
                let v = self.keep(v);
                self.set_local(*l, v.clone(), sp)?;
                v
            }
            TX::WalrusGlobal(..) => return refuse(sp, "a loop on the graphics card cannot assign a global variable", "write results to list elements"),
            TX::Spawn(_) => return refuse(sp, "'spawn' cannot be used on the graphics card", "start threads outside of the loop"),
            TX::ItemFn(..) | TX::ItemFnLater(..) => return refuse(sp, "a function value cannot be used on the graphics card", "call the function by its name"),
            TX::Op(n, v) => self.op(e, n, v)?,
            TX::Local(_) | TX::Global { .. } | TX::Field(..) | TX::TupleGet(..) | TX::Index(..) | TX::Unwrap(..) | TX::Cast(..) | TX::Block(..) => unreachable!("a place"),
        })
    }

    fn local_list(&mut self, t: Ty, len: u32, sp: Span) -> Res<Arr> {
        self.list_of(t, len, 16384, sp)
    }
    /// The library may have longer ones, of which every thread of a block has a part (team.rs)
    fn list_of(&mut self, t: Ty, len: u32, most: u32, sp: Span) -> Res<Arr> {
        if len > most {
            return refuse(sp, format!("a list of {len} elements is too long for one iteration on the graphics card"), "make one list before the loop, with a part for every iteration");
        }
        let first = self.k.regs.len();
        let parts = self.fresh(t, "list")?;
        if self.layout(t)?.is_none() {
            return Err(self.no_ref(t, sp));
        }
        for r in &mut self.k.regs[first..] {
            r.len = len.max(1);
        }
        self.out.push(KS::Fresh((first..self.k.regs.len()).collect()));
        Ok(Arr { len, elem: t, parts: Box::new(parts) })
    }

    /// A list of constants that never changes, as a part of the shader
    fn table(&mut self, n: Name, list: Ty) -> Res<Option<Val>> {
        if let Some(v) = self.made.get(&n) {
            return Ok(v.clone());
        }
        let v = self.make_table(n, list)?;
        self.made.insert(n, v.clone());
        Ok(v)
    }
    fn make_table(&mut self, n: Name, list: Ty) -> Res<Option<Val>> {
        let (Some(items), TyK::List(t)) = (self.tables.lists.get(&n).cloned(), self.c.t.k(list).clone()) else { return Ok(None) };
        let Some((_, _, leaves)) = self.layout(t)? else { return Ok(None) };
        if leaves.len() * items.len() > 1024 {
            return Ok(None);
        }
        // the elements may be calls such as vec3(0, 1, 0): what remains of them must be numbers
        let (first, saved) = (self.k.regs.len(), std::mem::take(&mut self.out));
        let mut fine = true;
        for x in &items {
            match self.val(x) {
                Ok(v) => {
                    let mut e = vec![];
                    Lower::numbers_of(&v, &mut e);
                    self.out.push(KS::Out(String::new(), String::new(), e));
                }
                Err(_) => fine = false,
            }
        }
        let mut body = std::mem::replace(&mut self.out, saved);
        if !fine {
            return Ok(None);
        }
        let mut count: HashMap<Reg, u32> = HashMap::new();
        walk(&body, &mut |s| if let KS::Set(r, _) = s {
            *count.entry(*r).or_insert(0) += 1;
        }, &mut |_| {});
        for r in first..self.k.regs.len() {
            self.k.regs[r].single = count.get(&r) == Some(&1);
        }
        forward(&mut body, &self.k.regs, &mut Defs::new(), &mut Renew::default());
        let mut columns: Vec<Vec<KX>> = vec![vec![]; leaves.len()];
        for s in &body {
            let KS::Out(_, _, v) = s else { continue };
            if v.len() != leaves.len() || !v.iter().all(|e| e.is_const()) {
                return Ok(None);
            }
            v.iter().zip(&mut columns).for_each(|(e, c)| c.push(e.k.clone()));
        }
        let first = self.k.regs.len();
        let name = match n {
            Name::Local(_, l) => self.acts[0].locals[l as usize].name.clone(),
            Name::Global(g) => self.c.globals[g as usize].name.clone(),
        };
        let parts = self.fresh(t, &name)?;
        for (r, c) in self.k.regs[first..].iter_mut().zip(columns) {
            r.len = items.len() as u32;
            r.table = Some(c);
        }
        Ok(Some(Val::Local(Arr { len: items.len() as u32, elem: t, parts: Box::new(parts) })))
    }

    fn op(&mut self, e: &TE, n: &'static str, v: &[TE]) -> Res<Val> {
        let sp = e.sp;
        Ok(match n {
            "len" => {
                if let Some(a) = self.array_of(&v[0]) {
                    let a = a.clone();
                    let Val::Host(h) = self.val(&a)? else { return Err(self.no_ref(a.ty, sp)) };
                    return Ok(Val::Num(self.dims(&h, 1, sp)?.remove(0)));
                }
                let x = self.val(&v[0])?;
                Val::Num(self.length(x, v[0].ty, sp)?)
            }
            "abs" => {
                let x = self.num(&v[0])?;
                let x = if x.t.is_int() { self.keep_num(x) } else { x };
                Val::Num(match x.t {
                    KT::Int(k) if !k.signed() => x,
                    KT::Int(_) => sel(cmp(CmpOp::Lt, x.clone(), int(0, x.t, sp), sp), ke(KX::Neg(x.clone()), x.t, sp), x),
                    t => ke(KX::Fun("fabs", vec![x]), t, sp),
                })
            }
            "min2" | "max2" => {
                let x = self.nums(&[&v[0], &v[1]])?;
                Val::Num(min_max(n == "min2", x[0].clone(), x[1].clone(), sp))
            }
            "round" => {
                let x = self.num(&v[0])?;
                Val::Num(num(INT, ke(KX::Fun("rint", vec![x.clone()]), x.t, sp), sp))
            }
            "int.bit_count" => {
                let x = self.num(&v[0])?;
                Val::Num(ke(KX::Fun("bitCount", vec![x]), INT, sp))
            }
            "int.bit_length" => {
                let x = self.num(&v[0])?;
                Val::Num(ke(KX::Fun("bitLength", vec![x]), INT, sp))
            }
            "float.is_integer" => {
                let x = self.num(&v[0])?;
                let x = self.keep_num(x);
                Val::Num(cmp(CmpOp::Eq, ke(KX::Fun("floor", vec![x.clone()]), x.t, sp), x, sp))
            }
            "never" => {
                self.val(&v[0])?;
                self.out.push(KS::Stop);
                match self.shape(e.ty)? {
                    Shape::Ref => return Err(self.no_ref(e.ty, sp)),
                    _ => self.zero(e.ty, sp)?,
                }
            }
            "raise" => {
                self.raise(&v[0], sp)?;
                Val::Unit
            }
            "zero" | "unset" => self.zero(e.ty, sp)?,
            "repeat" | "list.zeroed" => {
                let TyK::List(t) = *self.c.t.k(e.ty) else { return Err(self.no_ref(e.ty, sp)) };
                let count = self.num(if n == "repeat" { &v[1] } else { &v[0] })?;
                let Some(count) = count.as_int() else {
                    return refuse(sp, "a list that a loop on the graphics card makes needs a length that is known when the program is compiled", "write a number, or a name that is assigned once: SIZE = 16");
                };
                let items = match (n, v.first().map(|x| &x.k)) {
                    ("repeat", Some(TX::List(items))) => {
                        let vs = self.vals(&items.iter().collect::<Vec<_>>())?;
                        vs.into_iter().map(|v| self.keep(v)).collect()
                    }
                    ("repeat", _) => return refuse(sp, "only a list with fixed elements can be repeated on the graphics card", "write [0.0] * 8"),
                    _ => vec![self.zero(t, sp)?],
                };
                let len = (count.max(0) * items.len() as i128).min(1 << 20) as u32;
                let a = self.local_list(t, len, sp)?;
                if let [one] = &items[..] {
                    // the same value everywhere
                    let i = self.reg(I32, "i");
                    self.fixed.insert(i);
                    self.k.spread.insert(i);
                    let mut l = self.local_element(&a.parts, &ke(KX::Reg(i), I32, sp));
                    let saved = std::mem::take(&mut self.out);
                    let r = self.store(&mut l, one.clone(), t, sp);
                    let body = std::mem::replace(&mut self.out, saved);
                    r?;
                    self.out.push(KS::For { var: i, lo: int(0, I32, sp), hi: int(len as i128, I32, sp), step: 1, body });
                } else {
                    for k in 0..len {
                        let mut l = self.local_element(&a.parts, &int(k as i128, INT, sp));
                        self.store(&mut l, items[k as usize % items.len()].clone(), t, sp)?;
                    }
                }
                Val::Local(a)
            }
            "list.copy" => match self.val(&v[0])? {
                Val::Local(a) => {
                    let b = self.local_list(a.elem, a.len, sp)?;
                    for k in 0..a.len {
                        let at = int(k as i128, INT, sp);
                        let (from, mut to) = (self.local_element(&a.parts, &at), self.local_element(&b.parts, &at));
                        let x = self.load(&from, sp)?;
                        self.store(&mut to, x, a.elem, sp)?;
                    }
                    Val::Local(b)
                }
                _ => return refuse(sp, "a list from outside of the loop cannot be copied on the graphics card", "read its elements one by one"),
            },
            "in.list" => {
                let x = self.val(&v[0])?;
                let x = self.keep(x);
                let Val::Local(a) = self.val(&v[1])? else {
                    return refuse(sp, "'in' for a list from outside of the loop is slow and not supported on the graphics card", "write a loop over the elements, or use a table of bools");
                };
                let mut r = yes(false, sp);
                for k in 0..a.len {
                    let l = self.local_element(&a.parts, &int(k as i128, INT, sp));
                    let y = self.load(&l, sp)?;
                    let one = self.equal(x.clone(), y, a.elem, sp)?;
                    r = or(r, one);
                }
                Val::Num(r)
            }
            "unpack.check" => {
                let x = self.val(&v[0])?;
                let n = self.length(x, v[0].ty, sp)?;
                let want = self.num(&v[1])?;
                let ok = cmp(if matches!(v[2].k, TX::Bool(true)) { CmpOp::Eq } else { CmpOp::Ge }, n, want, sp);
                self.fail_unless(ok, Fault::Domain("cannot unpack: the list has another length"), sp);
                Val::Unit
            }
            "local.checked" => unreachable!("a place"),
            "print" | "eprint" => return refuse(sp, format!("'{n}' cannot run on the graphics card"), "write the numbers to a list and print them after the loop, or try the function without the card: gpu.use(False)"),
            "flush" => Val::Unit,
            _ => {
                let what = n.rsplit('.').next().unwrap();
                return Err(if n.starts_with("list.") {
                    no(sp, format!("'{what}' cannot be used on the graphics card: lists keep their length there")).hint("give the list its final length before the loop and assign elements")
                } else if n.starts_with("dict.") || n.starts_with("in.dict") || n.starts_with("set.") || n.starts_with("in.set") {
                    no(sp, "dicts and sets cannot be used on the graphics card").hint("put the data into lists of numbers or structs first")
                } else if n.starts_with("py.") {
                    no(sp, "Python objects cannot be used on the graphics card").hint("convert them first, for example with list[f32](x)")
                } else if n == "str" || n == "repr" || n.starts_with("str.") {
                    self.no_ref(STR, sp)
                } else {
                    no(sp, format!("'{what}' cannot be used on the graphics card"))
                });
            }
        })
    }

    // ---------------------------------------------------------------- calls

    fn call(&mut self, i: InstId, a: &[TE], caps: Vec<Loc>, sp: Span) -> Res<Val> {
        if let Some(v) = self.known_call(i, a, sp)? {
            return Ok(v);
        }
        let by_ptr = self.self_by_ptr(i);
        let mut args: Vec<(Val, usize)> = vec![];
        let mut me = None;
        for (k, x) in a.iter().enumerate() {
            if k == 0 && by_ptr {
                me = Some(self.loc(x)?);
                continue;
            }
            let v = self.val(x)?;
            args.push((v, self.out.len()));
        }
        let mut locs: Vec<Loc> = self.held(args).into_iter().map(Loc::Val).collect();
        if let Some(m) = me {
            // a method of a struct works on the original; one of a struct from outside on a copy, which it must not change
            let m = match m {
                Loc::Val(v @ Val::Host(_)) => Loc::Val(self.open(v, a[0].ty, sp)?),
                m => m,
            };
            locs.insert(0, m);
        }
        Ok(self.inline(i, locs, caps, sp)?.0)
    }

    fn self_by_ptr(&self, i: InstId) -> bool {
        let x = &self.c.insts[i as usize];
        x.item.is_none() && x.self_ty.is_some_and(|s| self.c.kind_of(s) == Some(ClassKind::Struct)) && !x.def.has_decorator("staticmethod")
    }

    /// Local variables that the function changes
    fn changes(&mut self, i: InstId) -> Rc<HashSet<LocalId>> {
        if let Some(s) = self.changed.get(&i) {
            return s.clone();
        }
        fn root(e: &TE) -> Option<LocalId> {
            match &e.k {
                TX::Local(l) => Some(*l),
                TX::Field(b, ..) | TX::Unwrap(b, _) | TX::Cast(b, _) | TX::TupleGet(b, _) => root(b),
                TX::Op("local.checked", v) => root(&v[0]),
                _ => None,
            }
        }
        let out = std::cell::RefCell::new(HashSet::new());
        let body = &self.c.insts[i as usize].body;
        tree::deep(&body.stmts, &mut |e| match &e.k {
            TX::Walrus(l, _) => {
                out.borrow_mut().insert(*l);
            }
            // a method of a struct may change it; a closure may change what it has captured
            TX::Call(f, a) if self.self_by_ptr(*f) => out.borrow_mut().extend(a.first().and_then(root)),
            TX::MakeItem(_, v) => out.borrow_mut().extend(v.iter().filter_map(root)),
            _ => {}
        }, &mut |s| match &s.k {
            SX::Set(p, _) | SX::Aug(p, ..) => out.borrow_mut().extend(root(p)),
            SX::For(src, ..) => src.iter().for_each(|s| out.borrow_mut().extend(s.vars.iter().copied())),
            _ => {}
        });
        let out = Rc::new(out.into_inner());
        self.changed.insert(i, out.clone());
        out
    }

    /// Puts the function in. The result, and the receiver of a method as it is afterwards.
    pub fn inline(&mut self, i: InstId, args: Vec<Loc>, caps: Vec<Loc>, sp: Span) -> Res<(Val, Loc)> {
        let x = &self.c.insts[i as usize];
        let (name, is_gen) = (x.def.name.replace("$raw", ""), x.is_gen);
        if self.stack.contains(&i) {
            return refuse(sp, format!("'{name}' calls itself, which is not possible on the graphics card"), "write it as a loop, with a list of fixed length as the stack: todo = [0] * 32");
        }
        if is_gen {
            return refuse(sp, "a generator cannot run on the graphics card", "write the loop out");
        }
        if x.def.body.is_none() && x.name != "<default>" {
            return refuse(sp, format!("'{name}' cannot run on the graphics card"), "it has no body");
        }
        let changed = self.changes(i);
        let by_ptr = self.self_by_ptr(i);
        let (params, locals, ret_ty) = {
            let x = &self.c.insts[i as usize];
            (x.body.params.clone(), Rc::new(x.body.locals.clone()), x.ret)
        };
        let mut env = HashMap::new();
        for (k, (l, a)) in params.iter().zip(args).enumerate() {
            let t = locals[*l as usize].ty;
            let loc = if k == 0 && by_ptr {
                match a {
                    Loc::Val(v) if changed.contains(l) => {
                        let mut f = self.fresh(t, &locals[*l as usize].name)?;
                        self.store(&mut f, v, t, sp)?;
                        f
                    }
                    a => a,
                }
            } else if changed.contains(l) {
                let v = self.load(&a, sp)?;
                let mut f = if self.is_plain(&v) || matches!(v, Val::Parts(_)) { self.fresh(t, &locals[*l as usize].name)? } else { Loc::New };
                self.store(&mut f, v, t, sp)?;
                f
            } else {
                let v = self.load(&a, sp)?;
                Loc::Val(self.keep(v))
            };
            env.insert(*l, loc);
        }
        for (l, x) in locals.iter().enumerate() {
            if let Store::Env(k) | Store::EnvCell(k) = x.store {
                if let Some(c) = caps.get(k as usize) {
                    env.insert(l as LocalId, c.clone());
                }
            }
        }
        let body = std::mem::take(&mut self.c.insts[i as usize].body);
        let mut returns = 0;
        tree::deep(&body.stmts, &mut |_| {}, &mut |s| returns += matches!(s.k, SX::Return(_)) as u32);
        let direct = returns == 0 || (returns == 1 && matches!(body.stmts.last().map(|s| &s.k), Some(SX::Return(_))));
        self.stack.push(i);
        self.acts.push(Act {
            locals, env, set: HashMap::new(), me: caps, ret_ty, ret: Loc::New, value: None, direct, done: None, loops: 0, returned: false, broke: vec![],
        });
        let flow = self.block(&body.stmts);
        let mut act = self.acts.pop().unwrap();
        self.stack.pop();
        self.c.insts[i as usize].body = body;
        let _ = flow.map_err(|e| if e.notes.len() < 4 { e.note(format!("'{name}' is called here, by a loop on the graphics card"), sp) } else { e })?;
        let me = params.first().and_then(|l| act.env.remove(l)).unwrap_or(Loc::New);
        let v = match (act.value.take(), &act.ret) {
            (Some(v), _) => v,
            (None, Loc::New) if matches!(self.shape(ret_ty)?, Shape::Unit | Shape::Ref) => Val::Unit,
            (None, Loc::New) => self.zero(ret_ty, sp)?, // it always raises
            (None, l) => self.load(l, sp)?,
        };
        Ok((v, me))
    }

    /// Functions of the library that the card has itself, or that need another way there
    fn known_call(&mut self, i: InstId, a: &[TE], sp: Span) -> Res<Option<Val>> {
        let x = &self.c.insts[i as usize];
        if !self.c.modules[x.module].is_std {
            return Ok(None);
        }
        let (module, name) = (self.c.modules[x.module].name.clone(), x.def.name.clone());
        Ok(match (module.as_str(), name.as_str()) {
            ("gpu", "__elements__") => return refuse(sp, "an array cannot be passed on as a list on the graphics card", "use its elements"),
            ("gpu", "tolist" | "get" | "copy" | "sum" | "min" | "max" | "mean" | "fill") if a.first().is_some_and(|x| self.is_array(x.ty)) => {
                return refuse(sp, format!("a whole array cannot be used at once inside of a loop on the graphics card: {name}()"), "call it before or after the loop, or loop over the elements");
            }
            ("gpu", "fetch_add") => {
                // the value before the addition; every caller gets another one
                let l = self.element_of(&a[0], &a[1], sp)?;
                let Loc::Buf(b, p, leaf) = l else { return refuse(sp, "fetch_add() needs a list or array of numbers", "for example counter = gpu.zeros(1, u32)") };
                let t = self.k.bufs[b].leaves[leaf].t;
                let v = self.num(&a[2])?;
                let r = self.reg(t, "old");
                self.fixed.insert(r);
                self.out.push(KS::Fetch(r, b, p, leaf, BinOp::Add, num(t, v, sp)));
                Some(Val::Num(ke(KX::Reg(r), t, sp)))
            }
            // a list whose elements are set before they are read
            ("gpu", "_room") => {
                let Some(count) = self.num(&a[1])?.as_int() else { return refuse(sp, "the length has to be known when the program is compiled", "write a number") };
                let l = self.list_of(a[0].ty, count.clamp(1, 1 << 20) as u32, 65536, sp)?;
                Some(Val::Local(l))
            }
            // one iteration waits for a number of another one
            ("gpu", "_tell" | "_told") => {
                let Loc::Buf(b, p, leaf) = self.element_of(&a[0], &a[1], sp)? else { return refuse(sp, "only an array can hold what an iteration waits for", "use gpu.zeros(n, u64)") };
                let t = self.k.bufs[b].leaves[leaf].t;
                if name == "_tell" {
                    let v = self.num(&a[2])?;
                    self.out.push(KS::Tell(b, p, num(t, v, sp)));
                    Some(Val::Unit)
                } else {
                    let r = self.reg(t, "told");
                    self.fixed.insert(r);
                    self.out.push(KS::Told(r, b, p));
                    Some(Val::Num(ke(KX::Reg(r), t, sp)))
                }
            }
            // looking into pictures: gpu.cyp turns everything into these
            ("gpu", "_sample" | "_level" | "_fetch" | "_extent" | "_shade") => {
                let me = self.val(&a[0])?;
                let n = match &me {
                    Val::Host(h) => h.key.strip_prefix('t').and_then(|n| n.parse::<usize>().ok()),
                    _ => None,
                };
                let Some(n) = n.filter(|_| self.k.stage != Stage::Loop) else {
                    return refuse(sp, "pictures can be read by @vertex and @fragment functions that have them as a parameter", "a loop on the graphics card reads arrays: pixels = gpu.array(...)");
                };
                let v = self.nums(&a[1..].iter().collect::<Vec<_>>())?;
                let deep = !matches!(self.texture_kind(a[0].ty), Some("sampler2D"));
                let (f, t, k) = match name.as_str() {
                    "_sample" => (if deep { "sample3" } else { "sample2" }, KT::F32, 4),
                    "_level" => (if deep { "level3" } else { "level2" }, KT::F32, 4),
                    "_fetch" => (if deep { "fetch3" } else { "fetch2" }, KT::F32, 4),
                    "_shade" => ("shadow", KT::F32, 1),
                    _ => if deep { ("size3", INT, 3) } else { ("size2", INT, 2) },
                };
                let regs: Vec<Reg> = (0..k).map(|_| self.reg(t, "tex")).collect();
                self.fixed.extend(&regs);
                self.out.push(KS::Tex(regs.clone(), f, n, v));
                let parts: Vec<Val> = regs.iter().map(|r| Val::Num(ke(KX::Reg(*r), t, sp))).collect();
                Some(if k == 1 { parts[0].clone() } else { Val::Parts(parts) })
            }
            // math.hypot(x, y) is calculated to the last digit on the processor; here it is the root of the sum, as before
            ("math", "_length2") => {
                let v = self.nums(&a.iter().collect::<Vec<_>>())?;
                Some(Val::Num(ke(KX::Fun("hypot", v), KT::F64, sp)))
            }
            ("math", "isnan" | "isinf" | "isfinite") => {
                let v = self.num(&a[0])?;
                let v = exact(&v, &Defs::new()).unwrap_or(v);
                Some(Val::Num(match name.as_str() {
                    "isnan" => ke(KX::Fun("isnan", vec![v]), KT::Bool, sp),
                    "isinf" => ke(KX::Fun("isinf", vec![v]), KT::Bool, sp),
                    _ => {
                        let v = self.keep_num(v);
                        not(or(ke(KX::Fun("isnan", vec![v.clone()]), KT::Bool, sp), ke(KX::Fun("isinf", vec![v]), KT::Bool, sp)))
                    }
                }))
            }
            ("random", _) => return refuse(sp, "the module random cannot be used on the graphics card: its numbers depend on the order of the calls", "every iteration can have numbers of its own: rng = gpu.Random(seed, i); rng.random()"),
            ("time" | "os" | "sys" | "json" | "re" | "requests" | "net" | "subprocess", _) => return refuse(sp, format!("{module}.{name}() cannot run on the graphics card"), "call it before or after the loop"),
            _ => None,
        })
    }
    /// The element of a list or array given as two arguments
    fn element_of(&mut self, a: &TE, i: &TE, sp: Span) -> Res<Loc> {
        if let Val::Host(h) = self.val(a)? {
            if self.is_array(h.e.ty) {
                return self.array_element(&h, i, sp);
            }
        }
        self.element(a, i, sp)
    }
    pub fn is_array(&self, t: Ty) -> bool {
        matches!(self.c.t.k(t), TyK::Adt(d, _) if self.c.class_def(*d).name == "ndarray" && {
            let m = &self.c.modules[self.c.classes[*d as usize].module];
            m.is_std && m.name == "gpu"
        })
    }

    /// The kind of picture that a parameter of a shader is
    pub fn texture_kind(&self, t: Ty) -> Option<&'static str> {
        let TyK::Adt(d, _) = self.c.t.k(t) else { return None };
        let m = &self.c.modules[self.c.classes[*d as usize].module];
        if !m.is_std || m.name != "gpu" {
            return None;
        }
        Some(match self.c.class_def(*d).name.as_str() {
            "Texture" => "sampler2D",
            "TextureArray" => "sampler2DArray",
            "Texture3D" => "sampler3D",
            "TextureCube" => "samplerCube",
            "ShadowMap" => "sampler2DShadow",
            _ => return None,
        })
    }

    fn call_c(&mut self, i: u32, a: &[TE], e: &TE) -> Res<Val> {
        let sp = e.sp;
        let def = self.c.externs[i as usize].def.clone();
        let header = def.ext.as_ref().and_then(|x| x.header.clone()).unwrap_or_default();
        let raw = def.name.strip_prefix("__builtin_").unwrap_or(&def.name).to_string();
        let unknown = || refuse(sp, format!("the C function '{}' cannot run on the graphics card", def.name), "only the functions of math and its relatives have a counterpart there");
        let of = |n: &str| match n {
            "glb_even" => Some("rint"),
            n => MATH.iter().find(|m| **m == n.trim_start_matches("glb_")).copied(),
        };
        let ret = self.c.externs[i as usize].ret;
        let float = matches!(self.c.t.k(ret), TyK::F32 | TyK::F64);
        let math = if float { of(&raw).or_else(|| raw.strip_suffix('f').and_then(of)) } else { None };
        if math.is_none() && !matches!(raw.as_str(), "cyb_f32" | "cyb_u32" | "cyb_f64" | "cyb_i64" | "cyb_word" | "cyb_int" | "cyb_low" | "cyb_high") && !raw.starts_with("cyg_") {
            return unknown();
        }
        let v = self.nums(&a.iter().collect::<Vec<_>>())?;
        let t = match self.shape(e.ty)? {
            Shape::Num(t) => t,
            Shape::Unit => KT::Bool,
            _ => return unknown(),
        };
        if let Some(m) = math {
            let m = if header == "math.h" && t == KT::F64 { CHECKED.iter().find(|c| c.0 == m).map_or(m, |c| c.1) } else { m };
            return Ok(Val::Num(ke(KX::Fun(m, v), t, sp)));
        }
        let name = match raw.as_str() {
            "cyb_f32" => "asFloat",
            "cyb_u32" => "asWord",
            "cyb_f64" => "asDouble",
            "cyb_i64" => "asLong",
            "cyb_word" | "cyb_int" => "same",
            "cyb_low" => "lowBit",
            "cyb_high" => "highBit",
            // the functions of the module gpu that only the card has: gpu.h has a counterpart for the processor
            "cyg_discard" => {
                if self.k.stage != Stage::Fragment {
                    return refuse(sp, "gpu.discard() only means something in a @fragment function", "it leaves out the pixel that is being drawn");
                }
                self.out.push(KS::Do("discard"));
                self.out.push(KS::Stop);
                return Ok(Val::Unit);
            }
            "cyg_dfdx" => "dfdx",
            "cyg_dfdy" => "dfdy",
            "cyg_fwidth" => "fwidth",
            "cyg_vertex" => "vertex",
            "cyg_instance" => "instance",
            "cyg_drawing" => "drawing",
            "cyg_front" => "front",
            "cyg_pixel_x" => "pixelX",
            "cyg_pixel_y" => "pixelY",
            _ => return unknown(),
        };
        if matches!(name, "dfdx" | "dfdy" | "fwidth" | "front" | "pixelX" | "pixelY") && self.k.stage != Stage::Fragment {
            return refuse(sp, "this only means something in a @fragment function", "it is about the pixel that is being drawn");
        }
        if matches!(name, "vertex" | "instance" | "drawing") && self.k.stage != Stage::Vertex {
            return refuse(sp, "this number is only known in a @vertex function", "hand it on in the result of the @vertex function");
        }
        Ok(Val::Num(ke(KX::Fun(name, v), t, sp)))
    }

    // ---------------------------------------------------------------- statements

    fn block(&mut self, b: &[TS]) -> Res<Flow> {
        let mut maybe = false;
        for (i, s) in b.iter().enumerate() {
            let rest = &b[i + 1..];
            let f = match &s.k {
                SX::If(c, x, y) => {
                    let c = self.num(c)?;
                    if let KX::Bool(on) = c.k {
                        self.block(if on { x } else { y })?
                    } else {
                        let (mut sx, fx) = self.sub(x)?;
                        let (mut sy, fy) = self.sub(y)?;
                        // `if c: return a` and more statements: those go into the other branch
                        match (fx, fy) {
                            (Flow::Returns, Flow::Falls) | (Flow::Falls, Flow::Returns) if !rest.is_empty() && self.act().loops == 0 => {
                                let side = if fx == Flow::Falls { &mut sx } else { &mut sy };
                                let saved = std::mem::replace(&mut self.out, std::mem::take(side));
                                let f = self.block(rest);
                                *side = std::mem::replace(&mut self.out, saved);
                                self.out.push(KS::If(c, sx, sy));
                                return Ok(Flow::Returns.or(f?));
                            }
                            _ => {}
                        }
                        self.out.push(KS::If(c, sx, sy));
                        fx.or(fy)
                    }
                }
                _ => self.stmt(s)?,
            };
            match f {
                Flow::Falls => {}
                Flow::Jumps | Flow::Returns => return Ok(if maybe && f == Flow::Falls { Flow::Maybe } else { f }),
                Flow::Maybe => {
                    let done = self.done();
                    let sp = s.sp;
                    let done = ke(KX::Reg(done), KT::Bool, sp);
                    if self.act().loops > 0 {
                        self.out.push(KS::If(done, vec![KS::Break], vec![]));
                        maybe = true;
                        continue;
                    }
                    if rest.is_empty() {
                        return Ok(Flow::Maybe);
                    }
                    let (r, f) = self.sub(rest)?;
                    self.out.push(KS::If(not(done), r, vec![]));
                    return Ok(if f == Flow::Returns { f } else { Flow::Maybe });
                }
            }
        }
        Ok(if maybe { Flow::Maybe } else { Flow::Falls })
    }
    fn done(&mut self) -> Reg {
        if let Some(r) = self.act().done {
            return r;
        }
        let r = self.reg(KT::Bool, "done");
        self.act().done = Some(r);
        r
    }

    fn stmt(&mut self, s: &TS) -> Res<Flow> {
        let sp = s.sp;
        match &s.k {
            SX::Expr(e) => {
                self.val(e)?;
                if self.c.t.sh(e.ty) == NEVER {
                    self.out.push(KS::Stop);
                    return Ok(Flow::Jumps);
                }
            }
            SX::Set(p, v) => {
                if let TX::Local(l) = p.k {
                    let v = self.val(v)?;
                    self.set_local(l, v, sp)?;
                } else {
                    if self.min_max_store(p, v)? {
                        return Ok(Flow::Falls);
                    }
                    let x = self.val(v)?;
                    let mark = self.out.len();
                    let mut l = self.loc(p)?;
                    let x = self.held(vec![(x, mark)]).remove(0);
                    self.check_store(&l, p, sp)?;
                    self.store(&mut l, x, p.ty, sp)?;
                }
            }
            SX::Aug(p, op, v) => {
                let l = self.loc(p)?;
                self.check_store(&l, p, sp)?;
                let x = self.num(v)?;
                match l {
                    Loc::Buf(b, at, leaf) => {
                        let t = self.k.bufs[b].leaves[leaf].t;
                        let x = if matches!(op, BinOp::Shl | BinOp::Shr) { x } else { num(t, x, sp) };
                        self.out.push(KS::Aug(b, at, leaf, *op, x));
                    }
                    mut l => {
                        let Val::Num(old) = self.load(&l, sp)? else { return Err(self.no_ref(p.ty, sp)) };
                        let new = bin(*op, old.t, old.clone(), x, sp);
                        self.store(&mut l, Val::Num(new), p.ty, sp)?;
                    }
                }
            }
            SX::If(..) => return self.block(std::slice::from_ref(s)),
            SX::Block(b) => return self.block(b),
            SX::While(c, b, other) => {
                let (pre, c) = self.sub_val(c)?;
                let Val::Num(c) = c else { return err(sp, "this condition cannot be translated for the graphics card") };
                let (mut body, broke, maybe) = self.loop_body(b, !other.is_empty())?;
                if pre.is_empty() {
                    self.out.push(KS::While(c, body));
                } else {
                    let mut all = pre;
                    all.push(KS::If(not(c), vec![KS::Break], vec![]));
                    all.append(&mut body);
                    self.out.push(KS::While(yes(true, sp), all));
                }
                return self.after_loop(broke, maybe, other, sp);
            }
            SX::For(src, b, other) => return self.for_loop(src, b, other, sp),
            SX::ParFor { var, lo, hi, body, .. } => {
                // already parallel outside
                let v = self.nums(&[lo, hi])?;
                let (lo, hi) = (self.keep_num(v[0].clone()), self.keep_num(v[1].clone()));
                let r = self.reg(INT, "i");
                self.fixed.insert(r);
                self.k.spread.insert(r);
                self.act().env.insert(*var, Loc::Val(Val::Num(ke(KX::Reg(r), INT, sp))));
                self.act().loops += 1;
                let b = self.sub(body);
                self.act().loops -= 1;
                self.out.push(KS::For { var: r, lo, hi, step: 1, body: b?.0 });
            }
            SX::Arms(arms) => return self.arms(arms, sp),
            SX::Return(v) => {
                let (direct, t) = (self.act().direct, self.act().ret_ty);
                if let Some(v) = v {
                    let x = self.val(v)?;
                    if direct {
                        self.act().value = Some(x);
                        return Ok(Flow::Returns);
                    }
                    let mut r = std::mem::replace(&mut self.act().ret, Loc::New);
                    if matches!(r, Loc::New) && (self.is_plain(&x) || matches!(x, Val::Parts(_))) {
                        r = self.fresh(t, "result")?;
                    }
                    let done = self.store(&mut r, x, t, sp);
                    self.act().ret = r;
                    done?;
                }
                let done = self.done();
                self.out.push(KS::Set(done, yes(true, sp)));
                if self.act().loops > 0 {
                    self.act().returned = true;
                    self.out.push(KS::Break);
                    return Ok(Flow::Jumps);
                }
                return Ok(Flow::Returns);
            }
            SX::Break => {
                if let Some(Some(r)) = self.act().broke.last().copied() {
                    self.out.push(KS::Set(r, yes(true, sp)));
                }
                self.out.push(KS::Break);
                return Ok(Flow::Jumps);
            }
            SX::Continue => {
                // `continue` of the parallel loop itself ends the iteration
                let end = self.act().loops == 0;
                self.out.push(if end { KS::Stop } else { KS::Continue });
                return Ok(Flow::Jumps);
            }
            SX::Raise(Some(e)) => {
                self.raise(e, sp)?;
                return Ok(Flow::Jumps);
            }
            SX::Raise(None) | SX::Try { .. } => return refuse(sp, "'try' and 'except' do not exist on the graphics card", "an error in the loop is raised after it: catch it there"),
            SX::Yield(_) => return refuse(sp, "a generator cannot run on the graphics card", "write the loop out"),
        }
        Ok(Flow::Falls)
    }

    /// a[k] = min(a[k], x): one step for the card, in case that several iterations meet there
    fn min_max_store(&mut self, p: &TE, v: &TE) -> Res<bool> {
        let TX::Op(n @ ("min2" | "max2"), a) = &v.k else { return Ok(false) };
        let same = |e: &TE| format!("{:?}", strip(e)) == format!("{:?}", strip(p));
        let Some(k) = a.iter().position(same).filter(|_| matches!(p.k, TX::Index(..) | TX::Field(..))) else { return Ok(false) };
        let l = self.loc(p)?;
        let Loc::Buf(b, at, leaf) = l else { return Ok(false) };
        let x = self.num(&a[1 - k])?;
        self.out.push(KS::Aug(b, at, leaf, if *n == "min2" { BinOp::Min } else { BinOp::Max }, x));
        Ok(true)
    }

    fn check_store(&mut self, l: &Loc, p: &TE, sp: Span) -> Res<()> {
        if let Loc::Val(_) = l {
            fn root(e: &TE) -> &TE {
                match &e.k {
                    TX::Field(b, ..) | TX::Unwrap(b, _) | TX::Cast(b, _) | TX::TupleGet(b, _) => root(b),
                    _ => e,
                }
            }
            let r = root(p);
            return Err(match &r.k {
                TX::Local(l) => {
                    let n = self.act().locals[*l as usize].name.clone();
                    no(sp, format!("a loop on the graphics card cannot change '{n}', which comes from outside of it"))
                }
                _ => no(sp, "a loop on the graphics card cannot change this"),
            }.hint("write results to list elements, or accumulate numbers with '+='"));
        }
        Ok(())
    }

    fn loop_body(&mut self, b: &[TS], other: bool) -> Res<(Vec<KS>, Option<Reg>, bool)> {
        let broke = if other {
            let r = self.reg(KT::Bool, "broke");
            self.out.push(KS::Set(r, yes(false, Span::default())));
            Some(r)
        } else {
            None
        };
        let before = std::mem::replace(&mut self.act().returned, false);
        self.act().loops += 1;
        self.act().broke.push(broke);
        let r = self.sub(b);
        self.act().broke.pop();
        self.act().loops -= 1;
        let maybe = std::mem::replace(&mut self.act().returned, before);
        if maybe {
            self.act().returned = true;
        }
        let (body, _) = r?;
        Ok((body, broke, maybe))
    }
    fn after_loop(&mut self, broke: Option<Reg>, maybe: bool, other: &[TS], sp: Span) -> Res<Flow> {
        if maybe && self.act().loops == 0 {
            self.act().returned = false;
        }
        let Some(r) = broke else { return Ok(if maybe { Flow::Maybe } else { Flow::Falls }) };
        let (s, f) = self.sub(other)?;
        let mut c = not(ke(KX::Reg(r), KT::Bool, sp));
        if maybe {
            let d = self.done();
            c = and(c, not(ke(KX::Reg(d), KT::Bool, sp)));
        }
        self.out.push(KS::If(c, s, vec![]));
        Ok(if maybe || f != Flow::Falls { Flow::Maybe } else { Flow::Falls })
    }

    fn for_loop(&mut self, src: &[LoopSrc], b: &[TS], other: &[TS], sp: Span) -> Res<Flow> {
        let whole = |t: KT, e: E| num(t, e, sp);
        // one range: the variable of the loop is the counter itself
        if let [LoopSrc { kind: Src::Range, e, vars }] = src {
            let v = self.nums(&[&e[0], &e[1], &e[2]])?;
            if let Some(step) = v[2].as_int().filter(|s| *s != 0 && s.unsigned_abs() < 1 << 30) {
                let (lo, hi) = (self.keep_num(whole(INT, v[0].clone())), self.keep_num(whole(INT, v[1].clone())));
                if let (Some(a), Some(b)) = (lo.as_int(), hi.as_int()) {
                    if if step > 0 { a >= b } else { a <= b } {
                        return self.block(other); // no round at all
                    }
                }
                let i = self.reg(INT, "i");
                self.fixed.insert(i);
                if self.c.inner_parallel.contains(&sp) {
                    self.k.spread.insert(i);
                }
                let saved = std::mem::take(&mut self.out);
                if vars[0] != u32::MAX {
                    self.set_local(vars[0], Val::Num(ke(KX::Reg(i), INT, sp)), sp)?;
                }
                let pre = std::mem::replace(&mut self.out, saved);
                let (body, broke, maybe) = self.loop_body(b, !other.is_empty())?;
                self.out.push(KS::For { var: i, lo, hi, step: step as i64, body: pre.into_iter().chain(body).collect() });
                return self.after_loop(broke, maybe, other, sp);
            }
        }
        // the number of rounds first, then every value from the number of the round
        enum One {
            Range(E, E),
            List(Val, Ty, Option<E>),
            Array(Rc<Host>, Option<E>),
        }
        let mut ones = vec![];
        let mut count: Option<E> = None;
        for s in src {
            let (one, n) = match s.kind {
                Src::Count => (One::Range(self.num(&s.e[0])?, int(1, INT, sp)), None),
                Src::Range | Src::RevRange => {
                    let v = self.nums(&[&s.e[0], &s.e[1], &s.e[2]])?;
                    let v: Vec<E> = v.into_iter().map(|x| self.keep_num(x)).collect();
                    let n = match v[2].as_int() {
                        Some(1) => bin(BinOp::Sub, INT, v[1].clone(), v[0].clone(), sp),
                        _ => ke(KX::Fun("rangeLen", v.clone()), INT, sp),
                    };
                    let n = self.keep_num(min_max(false, n, int(0, INT, sp), sp));
                    if s.kind == Src::Range {
                        (One::Range(v[0].clone(), v[2].clone()), Some(n))
                    } else {
                        let last = bin(BinOp::Sub, INT, n.clone(), int(1, INT, sp), sp);
                        let first = bin(BinOp::Add, INT, v[0].clone(), bin(BinOp::Mul, INT, last, v[2].clone(), sp), sp);
                        let first = self.keep_num(first);
                        (One::Range(first, ke(KX::Neg(v[2].clone()), INT, sp)), Some(n))
                    }
                }
                Src::List | Src::RevList => {
                    let back = s.kind == Src::RevList;
                    if let Some(a) = self.array_of(&s.e[0]) {
                        let a = a.clone();
                        let Val::Host(h) = self.val(&a)? else { return Err(self.no_ref(a.ty, sp)) };
                        let n = self.array_len(&h, sp)?;
                        (One::Array(h, back.then(|| n.clone())), Some(n))
                    } else {
                        let v = self.val(&s.e[0])?;
                        let n = self.length(v.clone(), s.e[0].ty, sp)?;
                        let TyK::List(t) = *self.c.t.k(s.e[0].ty) else { unreachable!("a list") };
                        (One::List(v, t, back.then(|| n.clone())), Some(n))
                    }
                }
                Src::Iter => match &s.e[0].k {
                    TX::Call(i, a) if self.is_lib(*i, "gpu", "__iter__") => {
                        let Val::Host(h) = self.val(&a[0])? else { return Err(self.no_ref(a[0].ty, sp)) };
                        let n = self.array_len(&h, sp)?;
                        (One::Array(h, None), Some(n))
                    }
                    _ => return refuse(sp, "a generator cannot run on the graphics card", "write the loop out"),
                },
                Src::Str => return Err(self.no_ref(STR, sp)),
                Src::DictKeys | Src::DictVals | Src::DictItems | Src::Set => return Err(self.no_ref(s.e[0].ty, sp)),
                Src::File | Src::Chan => return refuse(sp, "files and channels cannot be used on the graphics card", "read the data before the loop"),
            };
            if let Some(n) = n {
                count = Some(match count {
                    None => n,
                    Some(c) => min_max(true, c, n, sp),
                });
            }
            ones.push(one);
        }
        let hi = match count {
            Some(c) => self.keep_num(c),
            None => int(i32::MAX as i128, INT, sp),
        };
        if hi.as_int().is_some_and(|n| n <= 0) {
            return self.block(other); // no round at all
        }
        let i = self.reg(INT, "i");
        self.fixed.insert(i);
        let k = ke(KX::Reg(i), INT, sp);
        let saved = std::mem::take(&mut self.out);
        for (one, s) in ones.into_iter().zip(src) {
            let l = s.vars[0];
            if l == u32::MAX {
                continue;
            }
            let from = |n: Option<E>| match n {
                Some(n) => bin(BinOp::Sub, INT, bin(BinOp::Sub, INT, n, int(1, INT, sp), sp), k.clone(), sp),
                None => k.clone(),
            };
            let v = match one {
                One::Range(a, st) => Val::Num(bin(BinOp::Add, INT, a, bin(BinOp::Mul, INT, k.clone(), st, sp), sp)),
                One::List(Val::Host(h), t, n) => {
                    let b = self.buffer(&h, t, false, sp)?;
                    let at = self.keep_num(from(n));
                    let at = Rc::new(Place { index: vec![at], dims: vec![], sp });
                    let l = self.place_of(b, &at, t, &mut 0)?;
                    self.load(&l, sp)?
                }
                One::List(Val::Local(a), _, n) => {
                    let at = self.keep_num(from(n));
                    let l = self.local_element(&a.parts, &at);
                    self.load(&l, sp)?
                }
                One::List(..) => return Err(self.no_ref(s.e[0].ty, sp)),
                One::Array(h, n) => {
                    let at = self.keep_num(from(n));
                    let TyK::Adt(_, args) = self.c.t.k(h.e.ty).clone() else { unreachable!("an array") };
                    let b = self.buffer(&h, args[0], true, sp)?;
                    let dims = self.dims(&h, 1, sp)?;
                    let at = Rc::new(Place { index: vec![at], dims, sp });
                    let l = self.place_of(b, &at, args[0], &mut 0)?;
                    self.load(&l, sp)?
                }
            };
            self.set_local(l, v, sp)?;
        }
        let pre = std::mem::replace(&mut self.out, saved);
        let (body, broke, maybe) = self.loop_body(b, !other.is_empty())?;
        self.out.push(KS::For { var: i, lo: int(0, INT, sp), hi, step: 1, body: pre.into_iter().chain(body).collect() });
        self.after_loop(broke, maybe, other, sp)
    }

    fn arms(&mut self, arms: &[Arm], sp: Span) -> Res<Flow> {
        let Some((a, rest)) = arms.split_first() else { return Ok(Flow::Falls) };
        let c = self.num(&a.cond)?;
        let saved = std::mem::take(&mut self.out);
        let r = (|| {
            self.straight(&a.binds)?;
            let Some(g) = &a.guard else { return Ok((self.block(&a.body)?, None)) };
            let g = self.num(g)?;
            let hit = self.reg(KT::Bool, "hit");
            self.out.push(KS::Set(hit, g));
            let (b, f) = self.sub(&a.body)?;
            self.out.push(KS::If(ke(KX::Reg(hit), KT::Bool, sp), b, vec![]));
            Ok((f, Some(hit)))
        })();
        let mine = std::mem::replace(&mut self.out, saved);
        let (f, hit) = r?;
        let saved = std::mem::take(&mut self.out);
        let r = self.arms(rest, sp);
        let other = std::mem::replace(&mut self.out, saved);
        let g = r?;
        match hit {
            None => self.out.push(KS::If(c, mine, other)),
            Some(h) => {
                self.out.push(KS::Set(h, yes(false, sp)));
                self.out.push(KS::If(c, mine, vec![]));
                self.out.push(KS::If(not(ke(KX::Reg(h), KT::Bool, sp)), other, vec![]));
            }
        }
        Ok(f.or(g))
    }

    fn raise(&mut self, e: &TE, sp: Span) -> Res<()> {
        let mut text = String::new();
        let TX::New(init, a, _) = &e.k else {
            return refuse(sp, "only a new exception can be raised on the graphics card", "write raise ValueError(\"...\")");
        };
        for (k, x) in a.iter().enumerate() {
            match &x.k {
                TX::Str(s) if s.is_empty() => continue,
                TX::Str(s) => text = s.clone(),
                TX::FStr(p) => {
                    // the card cannot make texts: what is computed is left out
                    text = p.iter().map(|x| if let FP::Lit(l) = x { l.as_str() } else { "..." }).collect();
                    if let Some(k) = text.find("  (left: ") {
                        text.truncate(k);
                    }
                }
                _ => continue,
            }
            // `assert x` without a text has no message: what the report says is in the third field, _detail, see assert_fail and cyg_report in gpu.h
            if init.is_none() && k == 2 {
                text.insert(0, '\u{1}');
            }
            break;
        }
        self.out.push(KS::Fail(Fault::Raise(self.c.t.sh(e.ty), text), sp));
        self.out.push(KS::Stop);
        Ok(())
    }

    // ---------------------------------------------------------------- the loop itself

    /// Translates the body of a parallel loop of the function whose instance is `inst`
    pub fn parallel(mut self, inst: InstId, locals: &[Local], s: &TS) -> Res<Kernel> {
        let SX::ParFor { var, lo, hi, body, reductions, .. } = &s.k else { unreachable!("a parallel loop") };
        let sp = s.sp;
        self.stack.push(inst);
        self.acts.push(Act {
            locals: Rc::new(locals.to_vec()), env: HashMap::new(), set: HashMap::new(), me: vec![], ret_ty: UNIT, ret: Loc::New, value: None, direct: false,
            done: None, loops: 0, returned: false, broke: vec![],
        });
        let (lo, hi) = (self.bound(lo, Source::Low), self.bound(hi, Source::High));
        for (l, op) in reductions {
            let x = &locals[*l as usize];
            let t = self.kt(x.ty, sp)?;
            let r = self.reg(t, &x.name);
            self.k.sums.push(Sum { local: *l, reg: r, op: *op, t });
            self.act().env.insert(*l, Loc::Reg(r));
        }
        let i = self.reg(INT, &locals[*var as usize].name);
        self.fixed.insert(i);
        self.act().env.insert(*var, Loc::Val(Val::Num(ke(KX::Reg(i), INT, sp))));
        self.k.axes.push(Axis { reg: i, lo, hi });
        self.block(body).map_err(|e| e.note("in this loop, which '@gpu' sends to the graphics card", sp))?;
        self.finish();
        Ok(self.k)
    }
    /// A bound of the loop: as an expression when it is simple enough to reason about, else a number that the processor calculates
    fn bound(&mut self, e: &TE, other: Source) -> E {
        fn simple(e: &TE) -> bool {
            match &e.k {
                TX::Int(_) | TX::Local(_) | TX::Global { .. } => true,
                TX::Bin(BinOp::Add | BinOp::Sub | BinOp::Mul, a, b) => simple(a) && simple(b),
                TX::Field(b, ..) | TX::TupleGet(b, _) | TX::Num(b) => simple(b),
                TX::Op("len", v) => simple(&v[0]),
                TX::Op("min2" | "max2", v) => v.iter().all(simple),
                _ => false,
            }
        }
        if simple(e) {
            let (words, bufs) = (self.k.words.len(), self.k.bufs.len());
            if let Ok(x) = self.num(e) {
                if self.out.is_empty() {
                    return num(INT, x, e.sp);
                }
            }
            self.out.clear();
            self.k.words.truncate(words);
            self.words.retain(|_, w| *w < words);
            self.k.bufs.truncate(bufs);
            self.bufs.retain(|_, b| *b < bufs);
        }
        let key = format!("{other:?}");
        self.word(key, other, INT, "", e.sp)
    }

    /// f32(math.sin(x)) and the like through variables in between
    pub fn finish(&mut self) {
        self.settle();
        let mut body = std::mem::take(&mut self.k.body);
        let sums: HashSet<Reg> = self.k.sums.iter().map(|s| s.reg).collect();
        split(&mut body, &mut self.k.regs, &sums);
        self.out = body;
        self.settle();
        let mut body = std::mem::take(&mut self.k.body);
        forward(&mut body, &self.k.regs, &mut Defs::new(), &mut Renew::default());
        if self.k.stage != Stage::Loop {
            Renew::default().all(&mut body, &narrow);
            for r in &mut self.k.regs {
                if r.t == KT::F64 {
                    r.t = KT::F32;
                }
            }
        }
        self.out = body;
        self.settle();
        let mut defs = Defs::new();
        walk(&self.k.body, &mut |s| if let KS::Set(r, e) = s {
            let single = self.k.regs[*r].single && self.k.regs[*r].t == KT::F64;
            let mut fine = single;
            e.deep(&mut |x| fine &= match &x.k {
                KX::Reg(q) => self.k.regs[*q].single,
                KX::Load(..) | KX::Elem(..) => false,
                _ => true,
            });
            if fine {
                defs.insert(*r, e.clone());
            }
        }, &mut |_| {});
        let mut body = std::mem::take(&mut self.k.body);
        lighten_all(&mut body, &defs);
        self.out = body;
        self.settle();
        self.constant_lists();
    }
    /// Lists that the loop makes itself out of constants, and does not change, are made only once.
    fn constant_lists(&mut self) {
        let mut sets: HashMap<Reg, Option<Vec<Option<KX>>>> = HashMap::new();
        walk(&self.k.body, &mut |s| if let KS::SetElem(r, i, e) = s {
            let len = self.k.regs[*r].len as usize;
            let x = sets.entry(*r).or_insert_with(|| Some(vec![None; len]));
            let slot = x.as_mut().and_then(|v| v.get_mut(i.as_int()? as usize)).filter(|v| v.is_none() && e.is_const());
            match slot {
                Some(v) => *v = Some(e.k.clone()),
                None => *x = None,
            }
        }, &mut |_| {});
        let mut done = HashSet::new();
        for (r, v) in sets {
            if let Some(v) = v.and_then(|v| v.into_iter().collect::<Option<Vec<_>>>()) {
                self.k.regs[r].table = Some(v);
                done.insert(r);
            }
        }
        fn drop(b: &mut Vec<KS>, done: &HashSet<Reg>) {
            b.retain(|s| !matches!(s, KS::SetElem(r, ..) if done.contains(r)));
            b.iter_mut().for_each(|s| inner(s, &mut |b| drop(b, done)));
        }
        if !done.is_empty() {
            drop(&mut self.k.body, &done);
        }
    }
    /// Counts the assignments of every variable and drops those that nobody reads
    fn settle(&mut self) {
        let mut body = std::mem::take(&mut self.out);
        loop {
            let used = std::cell::RefCell::new(HashSet::new());
            walk(&body, &mut |_| {}, &mut |e| match &e.k {
                KX::Reg(r) | KX::Elem(r, _) => {
                    used.borrow_mut().insert(*r);
                }
                _ => {}
            });
            let mut used = used.into_inner();
            used.extend(self.k.sums.iter().map(|s| s.reg));
            if !prune(&mut body, &used, self.k.stage != Stage::Loop) {
                break;
            }
        }
        let mut sets = vec![0u32; self.k.regs.len()];
        walk(&body, &mut |s| match s {
            KS::Set(r, _) | KS::SetElem(r, ..) | KS::Fetch(r, ..) | KS::Told(r, ..) | KS::For { var: r, .. } => sets[*r] += 1,
            KS::Tex(v, ..) => v.iter().for_each(|r| sets[*r] += 1),
            _ => {}
        }, &mut |_| {});
        for (r, n) in self.k.regs.iter_mut().zip(&sets) {
            r.single = *n == 1;
        }
        for a in &self.k.axes {
            self.k.regs[a.reg].single = true;
        }
        for s in &self.k.sums {
            self.k.regs[s.reg].single = false;
        }
        self.k.body = body;
    }
}

/// Changes expressions: first the parts, then the whole. Loads of one element keep a common place.
#[derive(Default)]
struct Renew {
    places: HashMap<usize, Rc<Place>>,
}
impl Renew {
    fn expr(&mut self, e: &E, f: &dyn Fn(&E) -> Option<E>) -> E {
        let mut k = e.k.clone();
        let mut changed = false;
        let mut one = |x: &mut E, me: &mut Self| {
            let y = me.expr(x, f);
            changed |= !Rc::ptr_eq(x, &y);
            *x = y;
        };
        match &mut k {
            KX::Int(_) | KX::Float(_) | KX::Bool(_) | KX::Reg(_) | KX::Word(_) | KX::Len(_) => {}
            KX::Bin(_, a, b) | KX::Cmp(_, a, b) | KX::And(a, b) | KX::Or(a, b) => {
                one(a, self);
                one(b, self);
            }
            KX::Not(a) | KX::Neg(a) | KX::Inv(a) | KX::Num(a) | KX::Elem(_, a) => one(a, self),
            KX::Sel(a, b, c) => {
                one(a, self);
                one(b, self);
                one(c, self);
            }
            KX::Fun(_, v) => v.iter_mut().for_each(|x| one(x, self)),
            KX::Load(_, p, _) => {
                let old = Rc::as_ptr(p);
                self.place(p, f);
                changed = Rc::as_ptr(p) != old;
            }
        }
        let new = if changed { ke(k, e.t, e.sp) } else { e.clone() };
        f(&new).unwrap_or(new)
    }
    fn place(&mut self, p: &mut Rc<Place>, f: &dyn Fn(&E) -> Option<E>) {
        fn same(a: &E, b: &E) -> bool {
            Rc::ptr_eq(a, b) || match (&a.k, &b.k) {
                (KX::Reg(x), KX::Reg(y)) => x == y,
                (KX::Word(x), KX::Word(y)) => x == y,
                (KX::Len(x), KX::Len(y)) => x == y,
                (KX::Int(x), KX::Int(y)) => x == y,
                _ => false,
            }
        }
        let new = Place { index: p.index.iter().map(|x| self.expr(x, f)).collect(), dims: p.dims.iter().map(|x| self.expr(x, f)).collect(), sp: p.sp };
        let equal = |q: &Place| q.index.iter().chain(&q.dims).zip(new.index.iter().chain(&new.dims)).all(|(a, b)| same(a, b));
        if equal(p) {
            return;
        }
        let key = Rc::as_ptr(p) as usize;
        match self.places.get(&key) {
            Some(q) if equal(q) => *p = q.clone(),
            _ => {
                let q = Rc::new(new);
                self.places.insert(key, q.clone());
                // the old one stays alive, so that nothing else gets its address
                self.places.insert(usize::MAX - key, std::mem::replace(p, q));
            }
        }
    }
    /// The expressions of one statement, without those in inner blocks
    fn stmt(&mut self, s: &mut KS, f: &dyn Fn(&E) -> Option<E>) {
        match s {
            KS::Set(_, e) => *e = self.expr(e, f),
            KS::SetElem(_, i, e) => {
                *i = self.expr(i, f);
                *e = self.expr(e, f);
            }
            KS::Store(_, p, _, e) | KS::Aug(_, p, _, _, e) | KS::Fetch(_, _, p, _, _, e) => {
                self.place(p, f);
                *e = self.expr(e, f);
            }
            KS::Tell(_, p, e) => {
                self.place(p, f);
                *e = self.expr(e, f);
            }
            KS::Told(_, _, p) => self.place(p, f),
            KS::If(c, ..) | KS::While(c, _) => *c = self.expr(c, f),
            KS::For { lo, hi, .. } => {
                *lo = self.expr(lo, f);
                *hi = self.expr(hi, f);
            }
            KS::Tex(_, _, _, v) | KS::Out(_, _, v) => v.iter_mut().for_each(|e| *e = self.expr(e, f)),
            KS::Break | KS::Continue | KS::Fail(..) | KS::Stop | KS::Do(_) | KS::Fresh(_) => {}
        }
    }
    fn all(&mut self, b: &mut [KS], f: &dyn Fn(&E) -> Option<E>) {
        for s in b {
            self.stmt(s, f);
            inner(s, &mut |b| self.all(b, f));
        }
    }
}
/// The blocks in a statement
fn inner(s: &mut KS, f: &mut dyn FnMut(&mut Vec<KS>)) {
    match s {
        KS::If(_, x, y) => {
            f(x);
            f(y);
        }
        KS::For { body, .. } | KS::While(_, body) => f(body),
        _ => {}
    }
}

/// A variable that is assigned in several places, each for uses of its own (`for p in ...` twice), becomes several variables: then every one is
/// assigned once, and the analysis knows what is in it.
fn split(b: &mut [KS], regs: &mut Vec<RegInfo>, sums: &HashSet<Reg>) {
    let mut count: HashMap<Reg, u32> = HashMap::new();
    let mut other: HashSet<Reg> = sums.clone();
    walk(b, &mut |s| match s {
        KS::Set(r, _) => *count.entry(*r).or_insert(0) += 1,
        KS::Fetch(r, ..) | KS::Told(r, ..) | KS::For { var: r, .. } | KS::SetElem(r, ..) => {
            other.insert(*r);
        }
        KS::Tex(v, ..) => other.extend(v),
        _ => {}
    }, &mut |_| {});
    count.retain(|r, n| *n > 1 && !other.contains(r));
    if count.is_empty() {
        return;
    }
    fn inside(b: &[KS]) -> HashSet<Reg> {
        let mut out = HashSet::new();
        walk(b, &mut |s| if let KS::Set(r, _) = s {
            out.insert(*r);
        }, &mut |_| {});
        out
    }
    // Which place has given the variable its value? `now` holds those for which the answer is known.
    fn look(b: &[KS], count: &HashMap<Reg, u32>, now: &mut HashSet<Reg>, bad: &mut HashSet<Reg>) {
        for s in b {
            let mut inner: Vec<&[KS]> = vec![];
            let round = match s {
                KS::If(_, x, y) => {
                    inner.extend([&x[..], &y[..]]);
                    false
                }
                KS::For { body, .. } | KS::While(_, body) => {
                    inner.push(body);
                    true
                }
                _ => false,
            };
            let mut uses = |now: &HashSet<Reg>| each_expr(s, &mut |e| e.deep(&mut |x| if let KX::Reg(r) = &x.k {
                if count.contains_key(r) && !now.contains(r) {
                    bad.insert(*r);
                }
            }));
            let changed: HashSet<Reg> = inner.iter().flat_map(|b| inside(b)).collect();
            if matches!(s, KS::While(..)) {
                now.retain(|r| !changed.contains(r)); // the condition is tested after every round
            }
            uses(now);
            if round {
                now.retain(|r| !changed.contains(r));
            }
            for b in inner {
                look(b, count, &mut now.clone(), bad);
            }
            now.retain(|r| !changed.contains(r));
            if let KS::Set(r, _) = s {
                now.insert(*r);
            }
        }
    }
    let mut bad = HashSet::new();
    look(b, &count, &mut HashSet::new(), &mut bad);
    count.retain(|r, _| !bad.contains(r));
    fn rename(b: &mut [KS], count: &HashMap<Reg, u32>, regs: &mut Vec<RegInfo>, now: &mut HashMap<Reg, Reg>, new: &mut Renew, first: &mut HashSet<Reg>) {
        for s in b {
            new.stmt(s, &|e| if let KX::Reg(r) = &e.k { now.get(r).filter(|q| *q != r).map(|q| ke(KX::Reg(*q), e.t, e.sp)) } else { None });
            inner(s, &mut |b| rename(b, count, regs, &mut now.clone(), new, first));
            if let KS::Set(r, _) = s {
                if count.contains_key(r) {
                    let q = if first.insert(*r) { *r } else {
                        regs.push(regs[*r].clone());
                        regs.len() - 1
                    };
                    now.insert(*r, q);
                    *r = q;
                }
            }
        }
    }
    if !count.is_empty() {
        rename(b, &count, regs, &mut HashMap::new(), &mut Renew::default(), &mut HashSet::new());
    }
}
/// The expressions of one statement, without those in inner blocks
fn each_expr(s: &KS, f: &mut dyn FnMut(&E)) {
    match s {
        KS::Set(_, e) => f(e),
        KS::SetElem(_, i, e) => {
            f(i);
            f(e);
        }
        KS::Store(_, p, _, e) | KS::Aug(_, p, _, _, e) | KS::Fetch(_, _, p, _, _, e) => {
            p.index.iter().chain(&p.dims).for_each(&mut *f);
            f(e);
        }
        KS::Tell(_, p, e) => {
            p.index.iter().chain(&p.dims).for_each(&mut *f);
            f(e);
        }
        KS::Told(_, _, p) => p.index.iter().chain(&p.dims).for_each(f),
        KS::If(c, ..) | KS::While(c, _) => f(c),
        KS::For { lo, hi, .. } => {
            f(lo);
            f(hi);
        }
        KS::Tex(_, _, _, v) | KS::Out(_, _, v) => v.iter().for_each(f),
        KS::Break | KS::Continue | KS::Fail(..) | KS::Stop | KS::Do(_) | KS::Fresh(_) => {}
    }
}

/// Copies of variables that never change are replaced by the original, from the assignment to the end of the block: putting functions in makes many
/// of them, and every one costs time when the driver translates the shader.
fn forward(b: &mut [KS], regs: &[RegInfo], now: &mut Defs, new: &mut Renew) {
    let mut mine = vec![];
    for s in b {
        new.stmt(s, &|e| if let KX::Reg(r) = &e.k { now.get(r).cloned() } else { None });
        if let KS::Set(r, e) = &*s {
            let lasts = match &e.k {
                KX::Int(_) | KX::Float(_) | KX::Bool(_) | KX::Word(_) | KX::Len(_) => true,
                KX::Reg(q) => regs[*q].single,
                _ => false,
            };
            if lasts && regs[*r].single && e.t == regs[*r].t {
                now.insert(*r, e.clone());
                mine.push(*r);
            }
        }
        inner(s, &mut |b| forward(b, regs, now, new));
    }
    for r in mine {
        now.remove(&r);
    }
}

/// Drawing shaders calculate with 32 bits only: a float of the program is one of 32 bits there.
fn narrow(e: &E) -> Option<E> {
    let sp = e.sp;
    Some(match &e.k {
        KX::Num(x) if x.t == KT::F32 && e.t.is_float() => x.clone(),
        KX::Float(v) => ke(KX::Float(*v as f32 as f64), KT::F32, sp),
        // numbers with 64 bits in memory
        KX::Load(..) if e.t == KT::F64 => ke(KX::Num(e.clone()), KT::F32, sp),
        KX::Fun("asDouble", _) => ke(KX::Num(e.clone()), KT::F32, sp),
        KX::Fun("asLong", v) => ke(KX::Fun("asLong", vec![ke(KX::Num(v[0].clone()), KT::F64, sp)]), e.t, sp),
        k if e.t == KT::F64 => ke(k.clone(), KT::F32, sp),
        _ => return None,
    })
}

/// The expression without places in the source, for comparing
fn strip(e: &TE) -> TE {
    let mut e = e.clone();
    fn go(e: &mut TE) {
        e.sp = Span::default();
        match &mut e.k {
            TX::Index(a, b) | TX::Bin(_, a, b) => {
                go(a);
                go(b);
            }
            TX::Field(a, ..) | TX::TupleGet(a, _) | TX::Num(a) => go(a),
            TX::Call(_, v) | TX::Tuple(v) | TX::Op(_, v) => v.iter_mut().for_each(go),
            _ => {}
        }
    }
    go(&mut e);
    e
}

fn reads(v: &Val, regs: &HashSet<Reg>, bufs: &HashSet<usize>) -> bool {
    match v {
        Val::Num(e) => {
            let mut hit = false;
            e.deep(&mut |x| match &x.k {
                KX::Reg(r) | KX::Elem(r, _) => hit |= regs.contains(r),
                KX::Load(b, ..) => hit |= bufs.contains(b),
                _ => {}
            });
            hit
        }
        Val::Parts(v) => v.iter().any(|x| reads(x, regs, bufs)),
        _ => false,
    }
}

/// Can it be left out when nobody needs its value? Only when it cannot fail: abs(-2147483648), -x and i32(x) may raise an OverflowError, which the program has to see
fn idle(e: &KE) -> bool {
    let mut ok = true;
    e.deep(&mut |x| {
        let whole = x.t.is_int();
        ok &= match &x.k {
            KX::Load(..) | KX::Elem(..) => false,
            KX::Bin(op, ..) => !whole && !matches!(op, BinOp::Div | BinOp::FloorDiv | BinOp::Mod | BinOp::Pow),
            KX::Neg(_) => !whole,
            KX::Num(a) => !whole || a.t == KT::Bool || a.t.is_int() && a.t.range().0 >= x.t.range().0 && a.t.range().1 <= x.t.range().1,
            KX::Fun(f, _) => (!whole || matches!(*f, "min" | "max")) && !CHECKED.iter().any(|c| c.1 == *f),
            _ => true,
        }
    });
    ok
}
/// `quiet`: mistakes in calculations that nobody needs are not reported
fn prune(b: &mut Vec<KS>, used: &HashSet<Reg>, quiet: bool) -> bool {
    let n = b.len();
    let idle = |e: &KE| quiet || idle(e);
    b.retain(|s| match s {
        KS::Set(r, e) => used.contains(r) || !idle(e),
        KS::SetElem(r, _, e) => used.contains(r) || !idle(e),
        KS::If(c, x, y) => !(x.is_empty() && y.is_empty() && idle(c)),
        KS::Tex(v, ..) => v.iter().any(|r| used.contains(r)),
        _ => true,
    });
    let mut hit = b.len() != n;
    for s in b {
        match s {
            KS::If(_, x, y) => {
                hit |= prune(x, used, quiet);
                hit |= prune(y, used, quiet);
            }
            KS::For { body, .. } | KS::While(_, body) => hit |= prune(body, used, quiet),
            _ => {}
        }
    }
    hit
}

/// How the program calls the thing, for comments and messages
fn host_name(c: &Checker, locals: Option<Rc<Vec<Local>>>, e: &TE) -> String {
    match &e.k {
        TX::Local(l) => locals.and_then(|v| v.get(*l as usize).map(|x| x.name.clone())).unwrap_or_default(),
        TX::Global { id, .. } => c.globals[*id as usize].name.clone(),
        TX::Field(b, i, _) => {
            let f = c.class_map.get(&c.t.sh(b.ty)).and_then(|k| c.class_insts[*k].fields.get(*i as usize)).map(|f| f.name.clone()).unwrap_or_default();
            format!("{}.{f}", host_name(c, locals, b))
        }
        TX::TupleGet(b, i) => format!("{}[{i}]", host_name(c, locals, b)),
        TX::Unwrap(b, _) | TX::Cast(b, _) => host_name(c, locals, b),
        _ => String::new(),
    }
}

// -------------------------------------------------------------------- expressions that simplify themselves

pub fn not(e: E) -> E {
    match &e.k {
        KX::Bool(b) => yes(!b, e.sp),
        KX::Not(x) => x.clone(),
        KX::Cmp(op, a, b) if a.t.is_int() && b.t.is_int() => {
            let op = match op {
                CmpOp::Lt => CmpOp::Ge,
                CmpOp::Le => CmpOp::Gt,
                CmpOp::Gt => CmpOp::Le,
                CmpOp::Ge => CmpOp::Lt,
                CmpOp::Eq => CmpOp::Ne,
                CmpOp::Ne => CmpOp::Eq,
                x => *x,
            };
            ke(KX::Cmp(op, a.clone(), b.clone()), KT::Bool, e.sp)
        }
        _ => ke(KX::Not(e.clone()), KT::Bool, e.sp),
    }
}
pub fn and(a: E, b: E) -> E {
    match (&a.k, &b.k) {
        (KX::Bool(true), _) => b,
        (KX::Bool(false), _) | (_, KX::Bool(true)) => a,
        _ => ke(KX::And(a.clone(), b), KT::Bool, a.sp),
    }
}
pub fn or(a: E, b: E) -> E {
    match (&a.k, &b.k) {
        (KX::Bool(false), _) => b,
        (KX::Bool(true), _) | (_, KX::Bool(false)) => a,
        _ => ke(KX::Or(a.clone(), b), KT::Bool, a.sp),
    }
}
fn sel(c: E, a: E, b: E) -> E {
    match c.k {
        KX::Bool(true) => a,
        KX::Bool(false) => b,
        _ => {
            let (t, sp) = (a.t, c.sp);
            ke(KX::Sel(c, a, b), t, sp)
        }
    }
}
fn min_max(less: bool, a: E, b: E, sp: Span) -> E {
    if let (Some(x), Some(y)) = (a.as_int(), b.as_int()) {
        return int(if less { x.min(y) } else { x.max(y) }, a.t, sp);
    }
    let t = a.t;
    ke(KX::Fun(if less { "min" } else { "max" }, vec![a, b]), t, sp)
}
fn cmp(op: CmpOp, a: E, b: E, sp: Span) -> E {
    if let (Some(x), Some(y)) = (a.as_int(), b.as_int()) {
        return yes(match op {
            CmpOp::Eq => x == y,
            CmpOp::Ne => x != y,
            CmpOp::Lt => x < y,
            CmpOp::Le => x <= y,
            CmpOp::Gt => x > y,
            _ => x >= y,
        }, sp);
    }
    if let (KX::Bool(x), KX::Bool(y)) = (&a.k, &b.k) {
        return yes((x == y) == (op == CmpOp::Eq), sp);
    }
    // two floats that are f32 in truth
    if a.t == KT::F64 || b.t == KT::F64 {
        if let (Some(x), Some(y)) = (exact(&a, &Defs::new()), exact(&b, &Defs::new())) {
            return ke(KX::Cmp(op, x, y), KT::Bool, sp);
        }
    }
    ke(KX::Cmp(op, a, b), KT::Bool, sp)
}
/// a op b, where both are converted to the type of the result first
pub fn bin(op: BinOp, t: KT, a: E, b: E, sp: Span) -> E {
    let shift = matches!(op, BinOp::Shl | BinOp::Shr);
    let (a, b) = (num(t, a, sp), if shift { b } else { num(t, b, sp) });
    if let (Some(x), Some(y), KT::Int(k)) = (a.as_int(), b.as_int(), t) {
        let r = match op {
            BinOp::Add => Some(x + y),
            BinOp::Sub => Some(x - y),
            BinOp::Mul => x.checked_mul(y),
            BinOp::FloorDiv if y != 0 => Some(x.div_euclid(y) - (y < 0 && x.rem_euclid(y) != 0) as i128),
            BinOp::And => Some(x & y),
            BinOp::Or => Some(x | y),
            BinOp::Xor => Some(x ^ y),
            BinOp::Shl if (0..63).contains(&y) => Some(x << y),
            BinOp::Shr if (0..64).contains(&y) => Some(x >> y),
            _ => None,
        };
        if let Some(r) = r.filter(|r| (k.range().0..=k.range().1).contains(r)) {
            return int(r, t, sp);
        }
    }
    if let (KX::Float(x), KX::Float(y)) = (&a.k, &b.k) {
        let r = match op {
            BinOp::Add => Some(x + y),
            BinOp::Sub => Some(x - y),
            BinOp::Mul => Some(x * y),
            BinOp::Div if *y != 0.0 => Some(x / y),
            _ => None,
        };
        if let Some(r) = r {
            return ke(KX::Float(if t == KT::F32 { r as f32 as f64 } else { r }), t, sp);
        }
    }
    match (op, a.as_int(), b.as_int()) {
        (BinOp::Add, Some(0), _) => return b,
        (BinOp::Add | BinOp::Sub, _, Some(0)) | (BinOp::Mul, _, Some(1)) => return a,
        (BinOp::Mul, Some(1), _) => return b,
        _ => {}
    }
    ke(KX::Bin(op, a, b), t, sp)
}
/// What variables that are assigned once hold
pub type Defs = HashMap<Reg, E>;

/// The same number as an f32, when it is one
fn exact(e: &E, d: &Defs) -> Option<E> {
    let sp = e.sp;
    if e.t == KT::F32 {
        return Some(e.clone());
    }
    match &e.k {
        KX::Reg(r) => exact(d.get(r)?, d),
        KX::Float(v) if *v as f32 as f64 == *v => Some(ke(KX::Float(*v), KT::F32, sp)),
        KX::Num(x) if x.t == KT::F32 => Some(x.clone()),
        KX::Num(x) if matches!(x.t, KT::Int(k) if k.bits() <= 16) || x.t == KT::Bool => Some(num(KT::F32, x.clone(), sp)),
        KX::Neg(x) => Some(ke(KX::Neg(exact(x, d)?), KT::F32, sp)),
        KX::Sel(c, a, b) => Some(ke(KX::Sel(c.clone(), exact(a, d)?, exact(b, d)?), KT::F32, sp)),
        KX::Fun(f, v) if EXACT.contains(f) => Some(ke(KX::Fun(f, v.iter().map(|x| exact(x, d)).collect::<Option<_>>()?), KT::F32, sp)),
        _ => None,
    }
}
/// f32(e) for a float: one calculation with numbers that are f32 (or whole numbers) gives the same when it is done with f32. Mathematical functions
/// are as exact as those of the card.
fn small(e: &E, d: &Defs) -> Option<E> {
    fn part(x: &E, d: &Defs) -> Option<E> {
        exact(x, d).or_else(|| match &x.k {
            KX::Num(y) if y.t.is_int() => Some(num(KT::F32, y.clone(), x.sp)),
            KX::Float(v) => Some(ke(KX::Float(*v as f32 as f64), KT::F32, x.sp)),
            KX::Reg(r) => part(d.get(r)?, d),
            _ => None,
        })
    }
    if let Some(x) = part(e, d) {
        return Some(x);
    }
    match &e.k {
        KX::Bin(op @ (BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div), a, b) => Some(ke(KX::Bin(*op, part(a, d)?, part(b, d)?), KT::F32, e.sp)),
        KX::Fun(f, v) if MATH.contains(&f.trim_end_matches('!')) => Some(ke(KX::Fun(f, v.iter().map(|x| part(x, d).or_else(|| small(x, d))).collect::<Option<_>>()?), KT::F32, e.sp)),
        KX::Neg(x) => Some(ke(KX::Neg(small(x, d)?), KT::F32, e.sp)),
        KX::Reg(r) => small(d.get(r)?, d),
        KX::Sel(c, a, b) => Some(ke(KX::Sel(c.clone(), small(a, d)?, small(b, d)?), KT::F32, e.sp)),
        _ => None,
    }
}
/// The expression with everything done in f32 that can be. Known variables are looked through.
fn lighten(e: &E, d: &Defs) -> E {
    let go = |x: &E| lighten(x, d);
    let sp = e.sp;
    let k = match &e.k {
        KX::Int(_) | KX::Float(_) | KX::Bool(_) | KX::Reg(_) | KX::Word(_) | KX::Len(_) | KX::Load(..) => return e.clone(),
        KX::Num(x) if x.t == KT::F64 && e.t == KT::F32 => match small(x, d) {
            Some(y) => return y,
            None => KX::Num(go(x)),
        },
        KX::Num(x) if x.t == KT::F64 && e.t.is_int() => KX::Num(exact(x, d).unwrap_or_else(|| go(x))),
        KX::Cmp(op, a, b) if a.t == KT::F64 || b.t == KT::F64 => match (exact(a, d), exact(b, d)) {
            (Some(a), Some(b)) => KX::Cmp(*op, a, b),
            _ => KX::Cmp(*op, go(a), go(b)),
        },
        KX::Fun(f @ ("isnan" | "isinf"), v) if v[0].t == KT::F64 => KX::Fun(f, vec![exact(&v[0], d).unwrap_or_else(|| go(&v[0]))]),
        KX::Bin(op, a, b) => KX::Bin(*op, go(a), go(b)),
        KX::Cmp(op, a, b) => KX::Cmp(*op, go(a), go(b)),
        KX::Not(a) => KX::Not(go(a)),
        KX::And(a, b) => KX::And(go(a), go(b)),
        KX::Or(a, b) => KX::Or(go(a), go(b)),
        KX::Neg(a) => KX::Neg(go(a)),
        KX::Inv(a) => KX::Inv(go(a)),
        KX::Sel(c, a, b) => KX::Sel(go(c), go(a), go(b)),
        KX::Num(a) => KX::Num(go(a)),
        KX::Fun(f, v) => KX::Fun(f, v.iter().map(go).collect()),
        KX::Elem(r, i) => KX::Elem(*r, go(i)),
    };
    ke(k, e.t, sp)
}
fn lighten_all(b: &mut [KS], d: &Defs) {
    for s in b {
        match s {
            KS::Set(_, e) | KS::Store(_, _, _, e) | KS::Aug(_, _, _, _, e) | KS::Fetch(_, _, _, _, _, e) | KS::Tell(_, _, e) => *e = lighten(e, d),
            KS::SetElem(_, i, e) => {
                *i = lighten(i, d);
                *e = lighten(e, d);
            }
            KS::If(c, x, y) => {
                *c = lighten(c, d);
                lighten_all(x, d);
                lighten_all(y, d);
            }
            KS::For { lo, hi, body, .. } => {
                *lo = lighten(lo, d);
                *hi = lighten(hi, d);
                lighten_all(body, d);
            }
            KS::While(c, body) => {
                *c = lighten(c, d);
                lighten_all(body, d);
            }
            KS::Tex(_, _, _, v) | KS::Out(_, _, v) => v.iter_mut().for_each(|e| *e = lighten(e, d)),
            _ => {}
        }
    }
}
/// Conversion to another type of number
pub fn num(t: KT, e: E, sp: Span) -> E {
    if e.t == t {
        return e;
    }
    match (&e.k, t) {
        (KX::Int(v), KT::F32) => return ke(KX::Float(*v as f32 as f64), t, sp),
        (KX::Int(v), KT::F64) => return ke(KX::Float(*v as f64), t, sp),
        (KX::Int(v), KT::Int(k)) if (k.range().0..=k.range().1).contains(v) => return int(*v, t, sp),
        (KX::Bool(b), KT::Int(_)) => return int(*b as i128, t, sp),
        (KX::Float(v), KT::F32) => return ke(KX::Float(*v as f32 as f64), t, sp),
        // a wider type and back
        (KX::Num(x), KT::Int(_)) if x.t == t && e.t.is_int() && x.t.range().0 >= e.t.range().0 && x.t.range().1 <= e.t.range().1 => return x.clone(),
        _ => {}
    }
    if e.t == KT::F64 {
        if t == KT::F32 {
            if let Some(x) = small(&e, &Defs::new()) {
                return x;
            }
        } else if t.is_int() {
            if let Some(x) = exact(&e, &Defs::new()) {
                return ke(KX::Num(x), t, sp);
            }
        }
    }
    ke(KX::Num(e), t, sp)
}
