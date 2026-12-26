//! Typed tree produced by the checker, one body per function instance, consumed by the C generator.
use crate::ast::{BinOp, CmpOp};
use crate::diag::Span;
use crate::types::Ty;

pub type LocalId = u32;
pub type InstId = u32;

#[derive(Clone, Debug)]
pub struct TE {
    pub k: TX,
    pub ty: Ty,
    pub sp: Span,
}

#[derive(Clone, Debug)]
pub enum FP {
    Lit(String),
    /// value, use repr, format spec (string expression)
    Val(TE, bool, Option<Box<TE>>),
}

#[derive(Clone, Debug)]
pub enum TX {
    Int(i128),
    Float(f64),
    Str(String),
    Bytes(Vec<u8>),
    Bool(bool),
    /// None: the absent optional, or the unit value.
    None,
    Local(LocalId),
    /// checked = may be read before it is assigned, verify at run time
    Global { id: u32, checked: bool },
    /// Implicit numeric widening or explicit conversion between number types.
    Num(Box<TE>),
    Some(Box<TE>),
    /// Optional to value; the flag asks for a run-time check.
    Unwrap(Box<TE>, bool),
    IsNone(Box<TE>),
    /// Reference cast along the class hierarchy; the flag asks for a run-time check (downcast of an unstable path).
    Cast(Box<TE>, bool),
    /// Function item to function value.
    ItemFn(Box<TE>, InstId),
    /// Same, while the parameter types are still unknown (index into the checker's deferred list).
    ItemFnLater(Box<TE>, u32),
    /// Class constructor or builtin wrapped as a value is desugared earlier.
    /// Nested function or lambda with the values (or cells) it captures.
    MakeItem(u32, Vec<TE>),
    SelfItem,
    /// Captured value `index` of a closure environment (defaults of nested functions).
    EnvGet(Box<TE>, u32, u32),
    Bin(BinOp, Box<TE>, Box<TE>),
    Cmp(CmpOp, Box<TE>, Box<TE>),
    Neg(Box<TE>),
    Inv(Box<TE>),
    Not(Box<TE>),
    /// and/or on values; result type is the node's type
    And(Box<TE>, Box<TE>),
    Or(Box<TE>, Box<TE>),
    Truthy(Box<TE>),
    Cond(Box<TE>, Box<TE>, Box<TE>),
    Coalesce(Box<TE>, Box<TE>),
    List(Vec<TE>),
    Tuple(Vec<TE>),
    Set(Vec<TE>),
    Dict(Vec<(TE, TE)>),
    Block(Vec<TS>, Box<TE>),
    /// Runs statements and yields no value.
    Call(InstId, Vec<TE>),
    /// Call of a nested function or bound method: environment first.
    CallItem(InstId, Box<TE>, Vec<TE>),
    CallVirt(u32, Vec<TE>),
    CallFn(Box<TE>, Vec<TE>),
    CallExtern(u32, Vec<TE>),
    /// Allocate a class/struct; run `__init__` (instance) or store the fields in order.
    /// The last list holds field defaults stored before `__init__` runs.
    New(Option<InstId>, Vec<TE>, Vec<(u32, TE)>),
    Variant(u32, Vec<TE>),
    VariantIs(Box<TE>, u32),
    VariantField(Box<TE>, u32, u32),
    Field(Box<TE>, u32, bool),
    TupleGet(Box<TE>, u32),
    Index(Box<TE>, Box<TE>),
    Slice(Box<TE>, [Option<Box<TE>>; 3]),
    IsInst(Box<TE>, Ty),
    FStr(Vec<FP>),
    Op(&'static str, Vec<TE>),
    Walrus(LocalId, Box<TE>),
    WalrusGlobal(u32, Box<TE>),
    Spawn(Box<TE>),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Src {
    /// e = [lo, hi, step]
    Range,
    RevRange,
    List,
    RevList,
    Str,
    DictKeys,
    DictVals,
    DictItems,
    Set,
    Iter,
    File,
    Chan,
    Count,
}

#[derive(Clone, Debug)]
pub struct LoopSrc {
    pub kind: Src,
    pub e: Vec<TE>,
    /// Loop variables: one, or key and value for DictItems.
    pub vars: Vec<LocalId>,
}

#[derive(Clone, Debug)]
pub struct Arm {
    pub cond: TE,
    pub binds: Vec<TS>,
    pub guard: Option<TE>,
    pub body: Vec<TS>,
}

#[derive(Clone, Debug)]
pub struct THandler {
    /// Exception classes; empty = catch everything.
    pub types: Vec<Ty>,
    pub var: Option<LocalId>,
    pub body: Vec<TS>,
}

#[derive(Clone, Debug)]
pub struct TS {
    pub k: SX,
    pub sp: Span,
}

#[derive(Clone, Debug)]
pub enum SX {
    Expr(TE),
    /// Store into a place expression (Local, Global, Field, Index, TupleGet is not a place).
    Set(TE, TE),
    /// place op= value for builtin operators
    Aug(TE, BinOp, TE),
    If(TE, Vec<TS>, Vec<TS>),
    While(TE, Vec<TS>, Vec<TS>),
    For(Vec<LoopSrc>, Vec<TS>, Vec<TS>),
    /// `gpu`: the loop runs on the graphics card, too; the number of its translation (u32::MAX until there is one).
    ParFor { var: LocalId, lo: TE, hi: TE, body: Vec<TS>, first_inner: LocalId, end_inner: LocalId, captures: Vec<LocalId>, reductions: Vec<(LocalId, BinOp)>, gpu: Option<u32> },
    Arms(Vec<Arm>),
    Return(Option<TE>),
    Break,
    Continue,
    Raise(Option<TE>),
    Try { body: Vec<TS>, handlers: Vec<THandler>, orelse: Vec<TS>, finally: Vec<TS> },
    Yield(TE),
    Block(Vec<TS>),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Store {
    Plain,
    /// Heap cell shared with closures.
    Cell,
    /// Captured by value: field of the environment.
    Env(u32),
    /// Captured cell: pointer stored in the environment.
    EnvCell(u32),
}

#[derive(Clone, Debug)]
pub struct Local {
    pub name: String,
    pub ty: Ty,
    pub store: Store,
    pub sp: Span,
    /// Loop variable of a non-negative range: skips the negative-index path. Bits bound the magnitude.
    pub bits: u32,
    pub nonneg: bool,
    /// Number of stores other than the loop header.
    pub writes: u32,
    /// Some read verifies at run time that it was assigned.
    pub flag: bool,
}

#[derive(Clone, Debug, Default)]
pub struct Body {
    pub locals: Vec<Local>,
    pub params: Vec<LocalId>,
    pub stmts: Vec<TS>,
}
