//! What one iteration of a loop on the card does, with everything explicit. There are only single numbers left (structs, tuples and optionals
//! are taken apart, field by field), buffers, and local arrays of a fixed length. Functions have been put in where they are called, so
//! that the analysis sees through them.
use crate::ast::{BinOp, CmpOp};
use crate::diag::Span;
use crate::tast::{LocalId, TE};
use crate::types::{IntK, Ty};
use std::collections::HashSet;
use std::rc::Rc;

/// Number of a variable
pub type Reg = usize;
pub type E = Rc<KE>;

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum KT {
    Bool,
    Int(IntK),
    F32,
    F64,
}
impl KT {
    pub fn is_int(self) -> bool {
        matches!(self, KT::Int(_))
    }
    pub fn is_float(self) -> bool {
        matches!(self, KT::F32 | KT::F64)
    }
    /// Bytes in the memory of the program
    pub fn size(self) -> u32 {
        match self {
            KT::Bool => 1,
            KT::Int(k) => k.bits() / 8,
            KT::F32 => 4,
            KT::F64 => 8,
        }
    }
    /// The values of a whole number of this type
    pub fn range(self) -> (i128, i128) {
        match self {
            KT::Int(k) => k.range(),
            KT::Bool => (0, 1),
            _ => (i64::MIN as i128, i64::MAX as i128),
        }
    }
}
pub const INT: KT = KT::Int(IntK::I64);
pub const I32: KT = KT::Int(IntK::I32);
pub const U32: KT = KT::Int(IntK::U32);

#[derive(Debug)]
pub struct KE {
    pub k: KX,
    pub t: KT,
    pub sp: Span,
}

/// Where in a buffer: one index for a list, one for each dimension of an array.
#[derive(Debug)]
pub struct Place {
    pub index: Vec<E>,
    /// The size of every dimension; empty for a list (its length is `Len`).
    pub dims: Vec<E>,
    pub sp: Span,
}

#[derive(Clone, Debug)]
pub enum KX {
    Int(i128),
    Float(f64),
    Bool(bool),
    Reg(Reg),
    /// A number from outside of the loop
    Word(usize),
    /// Number of elements of a list
    Len(usize),
    /// Both operands have the type of the result, except the count of a shift
    Bin(BinOp, E, E),
    Cmp(CmpOp, E, E),
    Not(E),
    And(E, E),
    Or(E, E),
    Neg(E),
    Inv(E),
    /// condition ? a : b; only one side is evaluated
    Sel(E, E, E),
    /// Conversion between number types; one that loses something is an error, as in the language
    Num(E),
    /// A function of mathematics or of the card by its GLSL-like name, see glsl.rs
    Fun(&'static str, Vec<E>),
    /// A number of an element of a buffer: which buffer, where, and which of the numbers that make up an element
    Load(usize, Rc<Place>, usize),
    /// Element of a local array
    Elem(Reg, E),
}

#[derive(Clone, Debug)]
pub enum KS {
    Set(Reg, E),
    SetElem(Reg, E, E),
    Store(usize, Rc<Place>, usize, E),
    /// element op= value: this may become an atomic operation
    Aug(usize, Rc<Place>, usize, BinOp, E),
    /// The value before the change goes into the variable
    Fetch(Reg, usize, Rc<Place>, usize, BinOp, E),
    /// Puts a number into an element, once in the whole loop; and waits for the number that an earlier iteration puts there (_tell and _told in std/gpu.cyp)
    Tell(usize, Rc<Place>, E),
    Told(Reg, usize, Rc<Place>),
    If(E, Vec<KS>, Vec<KS>),
    For { var: Reg, lo: E, hi: E, step: i64, body: Vec<KS> },
    While(E, Vec<KS>),
    Break,
    Continue,
    /// The program is wrong: remember where and how, and end this iteration
    Fail(Fault, Span),
    /// Ends this iteration
    Stop,
    /// A function without result, such as `discard`
    Do(&'static str),
    /// Local lists begin here: what they held before does not matter
    Fresh(Vec<Reg>),
    /// Looks into picture number n of the parameters: the variables for the results, and which function
    Tex(Vec<Reg>, &'static str, usize, Vec<E>),
    /// Something that a drawing shader hands on: its name, its type, its numbers
    Out(String, String, Vec<E>),
}

#[derive(Clone, PartialEq, Eq, Debug)]
pub enum Fault {
    Index,
    /// The index of an element that is assigned to: only the text of the exception differs
    Store,
    /// ZeroDivisionError with this text
    ZeroDivision(&'static str),
    Overflow,
    /// int(x) of a float outside of 32 bits
    Convert,
    NoValue,
    Shift,
    /// ValueError with this text
    Domain(&'static str),
    Unassigned(String),
    Rounds,
    /// A `raise` of the program: the class and the fixed part of the text
    Raise(Ty, String),
}

#[derive(Clone, Debug)]
pub struct RegInfo {
    pub t: KT,
    pub name: String,
    /// 0: a number; otherwise the length of a local array
    pub len: u32,
    /// Assigned in one place only
    pub single: bool,
    /// The elements of an array that never changes
    pub table: Option<Vec<KX>>,
}

/// A number inside of an element of a buffer
#[derive(Clone, Debug, PartialEq)]
pub struct Leaf {
    pub at: u32,
    pub t: KT,
}

#[derive(Clone, Debug)]
pub struct Buf {
    pub name: String,
    /// What it is on the processor: a list, or an array of the module gpu
    pub host: TE,
    pub array: bool,
    pub elem: Ty,
    pub size: u32,
    pub leaves: Vec<Leaf>,
}

#[derive(Clone, Debug)]
pub enum Source {
    /// The value of this expression
    Value(TE),
    /// Whether this optional has a value
    Has(TE),
    /// The first or last bound of the loop, when it is not a simple expression
    Low,
    High,
    /// A text of the shading language: an attribute or a uniform of a drawing shader
    Text(String),
}
#[derive(Clone, Debug)]
pub struct Word {
    pub from: Source,
    pub t: KT,
    pub name: String,
}

/// A variable from outside that the iterations add to
#[derive(Clone, Debug)]
pub struct Sum {
    pub local: LocalId,
    pub reg: Reg,
    pub op: BinOp,
    pub t: KT,
}

/// One of the merged loops
#[derive(Clone, Debug)]
pub struct Axis {
    pub reg: Reg,
    pub lo: E,
    pub hi: E,
}

#[derive(Clone, Copy, Default, Debug)]
pub struct Options {
    /// The iterations may touch the same elements: the programmer knows
    pub races: bool,
    /// Calculating with float (64 bits) inside of loops is wanted
    pub f64: bool,
    /// The processor makes sure that the loops inside are short: nobody has to look at the clock (own.rs)
    pub brief: bool,
    /// ... and the loop is many starts in one: a mistake needs the number of its round
    pub noted: bool,
}

/// What a drawing shader gets and gives
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Stage {
    Loop,
    Vertex,
    Fragment,
}

#[derive(Clone, Debug)]
pub struct Kernel {
    pub name: String,
    pub sp: Span,
    pub stage: Stage,
    pub opt: Options,
    pub regs: Vec<RegInfo>,
    pub bufs: Vec<Buf>,
    pub words: Vec<Word>,
    pub sums: Vec<Sum>,
    pub axes: Vec<Axis>,
    pub body: Vec<KS>,
    /// Of drawing shaders: the declarations of what goes in and out, and the names of the pictures
    pub decl: Vec<String>,
    /// Variables of inner loops that are `parallel for` in the program, or whose rounds do not depend on each other anyway
    pub spread: std::collections::HashSet<Reg>,
    pub textures: Vec<String>,
    /// The divisions `a / b` of two whole numbers: only the text of the exception differs from that of floats
    pub whole: HashSet<Span>,
}

pub fn ke(k: KX, t: KT, sp: Span) -> E {
    Rc::new(KE { k, t, sp })
}
pub fn int(v: i128, t: KT, sp: Span) -> E {
    ke(KX::Int(v), t, sp)
}
pub fn yes(b: bool, sp: Span) -> E {
    ke(KX::Bool(b), KT::Bool, sp)
}

impl KE {
    pub fn as_int(&self) -> Option<i128> {
        match &self.k {
            KX::Int(v) => Some(*v),
            _ => None,
        }
    }
    pub fn is_const(&self) -> bool {
        matches!(self.k, KX::Int(_) | KX::Float(_) | KX::Bool(_))
    }
    /// The parts of an expression
    pub fn each(&self, f: &mut dyn FnMut(&E)) {
        match &self.k {
            KX::Int(_) | KX::Float(_) | KX::Bool(_) | KX::Reg(_) | KX::Word(_) | KX::Len(_) => {}
            KX::Bin(_, a, b) | KX::Cmp(_, a, b) | KX::And(a, b) | KX::Or(a, b) => {
                f(a);
                f(b);
            }
            KX::Not(a) | KX::Neg(a) | KX::Inv(a) | KX::Num(a) | KX::Elem(_, a) => f(a),
            KX::Sel(a, b, c) => {
                f(a);
                f(b);
                f(c);
            }
            KX::Fun(_, v) => v.iter().for_each(f),
            KX::Load(_, p, _) => p.index.iter().chain(&p.dims).for_each(f),
        }
    }
    pub fn deep(&self, f: &mut dyn FnMut(&KE)) {
        f(self);
        self.each(&mut |x| x.deep(f));
    }
}

/// Every statement (first) and every expression in it, at any depth
pub fn walk(b: &[KS], fs: &mut dyn FnMut(&KS), fe: &mut dyn FnMut(&KE)) {
    for s in b {
        fs(s);
        let mut one = |e: &E| e.deep(fe);
        match s {
            KS::Set(_, e) => one(e),
            KS::SetElem(_, i, e) => {
                one(i);
                one(e);
            }
            KS::Store(_, p, _, e) | KS::Aug(_, p, _, _, e) | KS::Fetch(_, _, p, _, _, e) => {
                p.index.iter().chain(&p.dims).for_each(&mut one);
                one(e);
            }
            KS::Tell(_, p, e) => {
                p.index.iter().chain(&p.dims).for_each(&mut one);
                one(e);
            }
            KS::Told(_, _, p) => p.index.iter().chain(&p.dims).for_each(&mut one),
            KS::If(c, a, b) => {
                one(c);
                walk(a, fs, fe);
                walk(b, fs, fe);
            }
            KS::For { lo, hi, body, .. } => {
                one(lo);
                one(hi);
                walk(body, fs, fe);
            }
            KS::While(c, body) => {
                one(c);
                walk(body, fs, fe);
            }
            KS::Tex(_, _, _, v) | KS::Out(_, _, v) => v.iter().for_each(&mut one),
            KS::Break | KS::Continue | KS::Fail(..) | KS::Stop | KS::Do(_) | KS::Fresh(_) => {}
        }
    }
}
