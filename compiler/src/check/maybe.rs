//! Values that may be None where one is needed. A type `T?` that the program wrote obliges it to test the value first (an error of the compiler). Where
//! the type was only found out (`best = None` and later `best = 5`, `[None] * n`, a parameter without annotation), the program is taken as Python takes
//! it: the value is tested where it is used, and None raises the exception that Python raises there.
use super::*;
use crate::diag::Span;

/// What a program does with a value that turns out to be None
pub enum Use<'a> {
    /// The name of an attribute or method
    Attr(&'a str),
    /// The text of the TypeError after `'NoneType' object `
    Is(&'a str),
    /// The whole text of a TypeError
    Text(String),
}

impl Checker {
    /// Did the program write the type of this value?
    pub fn wrote(&mut self, fx: &Fx, v: &TE) -> bool {
        if self.from_python(fx.module) {
            return false; // `left: Node | None` in a .py file obliges nobody to test anything
        }
        match &v.k {
            TX::Local(l) => fx.annotated.contains(l) || self.param_written(fx, *l),
            TX::Global { id, .. } => self.globals[*id as usize].fixed || fx.annotated_globals.contains(id),
            TX::Field(b, i, _) if self.adt(b.ty).is_some() => {
                let ty = self.t.resolve(b.ty);
                let f = self.class_map.get(&ty).and_then(|c| self.class_insts[*c].fields.get(*i as usize));
                f.is_none_or(|f| f.fixed && !self.modules[f.module].is_std)
            }
            TX::Index(b, _) | TX::TupleGet(b, _) | TX::Unwrap(b, _) | TX::Cast(b, _) | TX::Some(b) => self.wrote(fx, b),
            TX::Call(i, _) | TX::CallItem(i, ..) => {
                let i = &self.insts[*i as usize];
                i.def.ret.is_some() && !self.modules[i.module].is_std
            }
            TX::Block(_, r) => self.wrote(fx, r),
            TX::Cond(_, a, b) => self.wrote(fx, a) || self.wrote(fx, b),
            TX::Op(..) | TX::None => false,
            _ => true,
        }
    }
    fn param_written(&self, fx: &Fx, l: LocalId) -> bool {
        let i = &self.insts[fx.inst as usize];
        let name = &fx.locals[l as usize].name;
        i.def.params.iter().any(|p| p.name == *name && p.ty.is_some()) && !self.modules[i.module].is_std
    }

    /// The value behind an option, with a test at run time, or None when the program has to test it itself.
    pub fn given(&mut self, fx: &Fx, v: &TE, how: Use) -> Option<TE> {
        let TyK::Opt(t) = *self.t.k(v.ty) else { return None };
        if self.t.is_var(t) || self.wrote(fx, v) {
            return None;
        }
        let (attr, text) = match how {
            Use::Attr(n) => (true, format!("'NoneType' object has no attribute '{n}'")),
            Use::Is(x) => (false, format!("'NoneType' object {x}")),
            Use::Text(x) => (false, x),
        };
        if self.nones.insert(v.sp, (attr, text)).is_none() && !self.modules[fx.module].is_std {
            self.remarks.push((v.sp, "this value may be None: it is tested here when the program runs".into()));
        }
        Some(te(TX::Unwrap(bx(v.clone()), true), t, v.sp))
    }
    /// The same for places that go on with whatever they get
    pub fn taken(&mut self, fx: &Fx, v: TE, how: Use) -> TE {
        self.given(fx, &v, how).unwrap_or(v)
    }
    /// The name of a type as Python's messages have it
    pub fn python_name(&self, t: Ty) -> String {
        match self.t.k(t) {
            TyK::Opt(_) => "NoneType".into(),
            TyK::Int(_) | TyK::Var(_) => "int".into(),
            TyK::F64 | TyK::F32 => "float".into(),
            TyK::List(x) if self.t.sh(*x) == U8 => "bytes".into(),
            TyK::Tuple(_) => "tuple".into(),
            TyK::Item(_) | TyK::Fn(..) => "function".into(),
            TyK::Iter(_) => "generator".into(),
            TyK::Unit => "NoneType".into(),
            _ if self.is_vartuple(t).is_some() => "tuple".into(),
            _ => self.t.show(t).split('[').next().unwrap_or("").to_string(),
        }
    }

    /// What an operator that Python only refuses when the program runs becomes in a .py file: both sides are evaluated, then the exception is raised.
    /// (Many programs do this in a function that nobody calls with such values, or count on the exception.)
    pub fn raises(&mut self, fx: &mut Fx, vals: Vec<TE>, class: &str, text: String, sp: Span) -> Res<TE> {
        let c = self.prelude_class(class);
        let e = self.construct(fx, c, None, calls::te_args(vec![te(TX::Str(text), STR, sp)]), None, sp)?;
        let pre = vals.into_iter().filter(|v| self.t.sh(v.ty) != UNIT).map(|v| TS { k: SX::Expr(v), sp }).collect();
        Ok(self.wrap_pre(pre, te(TX::Op("raise", vec![e]), NEVER, sp)))
    }
    /// One of these values never comes, because its expression always raises: then the operator, tuple or list that they are for never comes either, and it has no
    /// type. What stands before is evaluated. Otherwise the values are given back.
    pub fn never_of(&self, mut vals: Vec<TE>, sp: Span) -> Result<TE, Vec<TE>> {
        let Some(k) = vals.iter().position(|v| self.t.sh(v.ty) == NEVER) else { return Err(vals) };
        vals.truncate(k + 1);
        let last = vals.pop().unwrap();
        let pre = vals.into_iter().filter(|v| self.t.sh(v.ty) != UNIT).map(|v| TS { k: SX::Expr(v), sp }).collect();
        Ok(self.wrap_pre(pre, last))
    }
    /// The kinds of values whose operators Python itself defines; 0: anything else (the class of the value decides, or it may be None)
    pub(super) fn plain_kind(&self, t: Ty) -> u8 {
        match self.t.k(t) {
            TyK::Int(_) | TyK::Bool | TyK::F64 | TyK::F32 => 1,
            TyK::Var(_) if self.t.is_int_lit(t) => 1,
            TyK::Str => 2,
            TyK::List(x) if self.t.sh(*x) == U8 => 3,
            TyK::List(_) => 4,
            TyK::Tuple(_) => 5,
            TyK::Dict(..) => 6,
            TyK::Set(_) => 7,
            _ if self.is_vartuple(t).is_some() => 5,
            _ => 0,
        }
    }
    /// len(5), 5[0] and zip(*[5]) in a .py file: an exception when the program runs, as with the operators
    pub fn no_length(&self, fx: &Fx, t: Ty) -> bool {
        self.from_python(fx.module) && self.plain_kind(t) == 1
    }
    /// The TypeError that Python raises for `l op r`, if it always does for values of these types
    pub fn wrong_operands(&self, fx: &Fx, op: BinOp, l: Ty, r: Ty) -> Option<String> {
        use BinOp::*;
        if !self.from_python(fx.module) {
            return None;
        }
        let (a, b) = (self.plain_kind(l), self.plain_kind(r));
        let whole = |t: Ty| self.t.is_int(t) || self.t.sh(t) == BOOL;
        let sequence = |k: u8| (2..=5).contains(&k);
        let fine = a == 0 || b == 0 || match op {
            Add => a == b && a <= 5,
            Sub => a == b && (a == 1 || a == 7),
            Mul => a == 1 && b == 1 || sequence(a) && whole(r) || whole(l) && sequence(b),
            Div | FloorDiv | Pow => a == 1 && b == 1,
            Mod => a == 1 && b == 1 || a == 2 || a == 3,
            And | Or | Xor => whole(l) && whole(r) || a == b && a >= 6,
            Shl | Shr => whole(l) && whole(r),
            _ => true,
        };
        if fine {
            return None;
        }
        let (x, y) = (self.python_name(l), self.python_name(r));
        Some(match op {
            Add if matches!(a, 2 | 4 | 5) => format!("can only concatenate {x} (not \"{y}\") to {x}"),
            Add if a == 3 => format!("can't concat {y} to bytes"),
            Mul if sequence(a) || sequence(b) => format!("can't multiply sequence by non-int of type '{}'", if sequence(a) { &y } else { &x }),
            Pow => format!("unsupported operand type(s) for ** or pow(): '{x}' and '{y}'"),
            _ => format!("unsupported operand type(s) for {}: '{x}' and '{y}'", op.symbol()),
        })
    }
    /// `l op r` for values of kinds that have nothing in common: == is False, != is True, and the others raise
    pub fn unlike(&mut self, fx: &mut Fx, op: CmpOp, l: &TE, r: &TE, sp: Span) -> Res<Option<TE>> {
        let (a, b) = (self.plain_kind(l.ty), self.plain_kind(r.ty));
        if !self.from_python(fx.module) || a == 0 || b == 0 || a == b {
            return Ok(None);
        }
        if matches!(op, CmpOp::Eq | CmpOp::Ne | CmpOp::Is | CmpOp::IsNot) {
            let pre = [l, r].map(|v| TS { k: SX::Expr(v.clone()), sp }).to_vec();
            return Ok(Some(self.wrap_pre(pre, te(TX::Bool(matches!(op, CmpOp::Ne | CmpOp::IsNot)), BOOL, sp))));
        }
        let text = format!("'{}' not supported between instances of '{}' and '{}'", op.symbol(), self.python_name(l.ty), self.python_name(r.ty));
        self.raises(fx, vec![l.clone(), r.clone()], "TypeError", text, sp).map(Some)
    }

    /// type(x) in a .py file: a value that prints as `<class 'int'>`, has a `__name__` and can be compared (in a .cyp file type(x) is the name)
    pub fn python_type(&mut self, fx: &mut Fx, v: TE, sp: Span) -> Res<TE> {
        let class = self.prelude_class("_TypeOf");
        let ty = self.t.mk(TyK::Adt(class, vec![]));
        if let TyK::Opt(x) = *self.t.k(v.ty) {
            return self.with_temp(fx, v, |c, fx, v| {
                let none = te(TX::IsNone(bx(v.clone())), BOOL, sp);
                let some = c.python_type(fx, te(TX::Unwrap(bx(v), false), x, sp), sp)?;
                let no = c.construct(fx, class, None, calls::te_args(vec![te(TX::Str("NoneType".into()), STR, sp)]), None, sp)?;
                Ok(te(TX::Cond(bx(none), bx(no), bx(some)), ty, sp))
            });
        }
        let mut pre = vec![];
        let name = if self.is_json(v.ty) { self.method_call(fx, v, "_type_name", &[], None, sp)? } else {
            match self.adt(v.ty) {
                Some((c, _)) if self.is_vartuple(v.ty).is_none() => {
                    // the class itself, or one below it: told when the program runs
                    let m = &self.modules[self.classes[c as usize].module];
                    let from = if m.is_std { m.name.split('.').next().unwrap_or("").to_string() } else { m.name.clone() };
                    let from = match from.as_str() {
                        "prelude" => String::new(),
                        x if x.starts_with("_np") => "numpy.".into(),
                        x => format!("{x}."),
                    };
                    let known = matches!(self.class_def(c).kind, ClassKind::Struct | ClassKind::Enum);
                    if known {
                        let text = format!("{from}{}", self.class_def(c).name);
                        pre.push(TS { k: SX::Expr(v), sp });
                        te(TX::Str(text), STR, sp)
                    } else {
                        // (without the type arguments that Cypra knows: deque, not deque[int])
                        let n = self.member(fx, te(TX::Op("typename", vec![v]), STR, sp), "__name__", sp)?;
                        te(TX::FStr(vec![FP::Lit(from), FP::Val(n, false, None)]), STR, sp)
                    }
                }
                _ => {
                    let n = self.python_name(v.ty);
                    if self.t.sh(v.ty) != UNIT {
                        pre.push(TS { k: SX::Expr(v), sp });
                    }
                    te(TX::Str(n), STR, sp)
                }
            }
        };
        let r = self.construct(fx, class, None, calls::te_args(vec![name]), None, sp)?;
        Ok(self.wrap_pre(pre, r))
    }
}
