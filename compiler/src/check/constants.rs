//! Module variables that are assigned once, at the top level, with a number that is known at compile time (`SIZE = 4 * 128`) are replaced by
//! that number everywhere. The C compiler can then specialise loops and functions for it, as it does for constants in C. The names in
//! `ADD, SUB, MUL = range(3)` are such variables, too. The same holds for tuples of numbers (`STEPS = (1, -1, 16, -16)`): `for d in STEPS`
//! and STEPS[2] need no tuple when the program runs. And for short texts
//! (`QUOTE = '"'`, `VOWELS = "aeiou"`): comparing with a text that is known, or looking for a character in it, is a test on numbers.
use super::*;

impl Checker {
    pub fn fold_constants(&mut self) {
        // every assignment in the whole program, also by := and by parallel loops that add to a variable; a deletion counts, too
        let mut writes: HashMap<u32, u32> = HashMap::new();
        for i in 0..self.insts.len() {
            let mut stmts = std::mem::take(&mut self.insts[i].body.stmts);
            each_target(&mut stmts, &mut |e| if let TX::Global { id, .. } | TX::WalrusGlobal(id, _) = e.k { *writes.entry(id).or_default() += 1 });
            each_block(&mut stmts, &mut |e| if let TX::Op("name.del", v) = &e.k { if let TX::Global { id, .. } = v[0].k { *writes.entry(id).or_default() += 1 } });
            self.insts[i].body.stmts = stmts;
        }
        let mut known: HashMap<u32, TX> = HashMap::new();
        let mut tables: HashMap<u32, Vec<TE>> = HashMap::new();
        for i in self.inits.clone() {
            let stmts = std::mem::take(&mut self.insts[i as usize].body.stmts);
            // A, B = 4, 8 goes through a hidden tuple
            let mut tuples: HashMap<LocalId, Vec<Option<TX>>> = HashMap::new();
            // As long as nothing was called, no function can have read a variable before its assignment.
            let mut quiet = true;
            for s in &stmts {
                let items = if let SX::Set(_, v) = &s.k { self.range_items(v, &known, &tuples) } else { None };
                quiet &= silent(s) || items.is_some() || unpacks(s, &tuples);
                let SX::Set(p, v) = &s.k else { continue };
                match (&p.k, &v.k) {
                    (TX::Local(l), _) if items.is_some() => {
                        tuples.insert(*l, items.unwrap());
                    }
                    (TX::Local(l), TX::Tuple(items)) => {
                        let items = items.iter().map(|x| self.number(x, &known, &tuples).or_else(|| self.short_text(x, &known, &tuples))).collect();
                        tuples.insert(*l, items);
                    }
                    (TX::Local(l), _) => {
                        tuples.remove(l);
                    }
                    (TX::Global { id, .. }, _) => {
                        let g = &self.globals[*id as usize];
                        if g.writes == 1 && writes.get(id) == Some(&1) && (quiet || !g.needs_flag) && self.t.sh(g.ty) == self.t.sh(v.ty) {
                            if let Some(x) = self.number(v, &known, &tuples).or_else(|| self.small_tuple(v, &known, &tuples)).or_else(|| self.short_text(v, &known, &tuples)) {
                                known.insert(*id, x);
                            }
                            if let Some(TE { k: TX::Tuple(items), .. }) = self.table(v, &known, &tables, &tuples) {
                                tables.insert(*id, items);
                            }
                        }
                    }
                    _ => {}
                }
            }
            self.insts[i as usize].body.stmts = stmts;
        }
        if known.is_empty() && tables.is_empty() {
            return;
        }
        for i in 0..self.insts.len() {
            let mut stmts = std::mem::take(&mut self.insts[i].body.stmts);
            each_block(&mut stmts, &mut |e| match &mut e.k {
                TX::Global { id, .. } => {
                    if let Some(x) = known.get(id) {
                        e.k = x.clone();
                    }
                }
                TX::TupleGet(t, k) => {
                    let item = match &t.k {
                        TX::Global { id, .. } => tables.get(id).map(|v| &v[*k as usize]),
                        TX::Tuple(v) if v.iter().all(number) => Some(&v[*k as usize]),
                        _ => None,
                    };
                    if let Some(x) = item {
                        e.k = x.k.clone();
                    }
                }
                TX::Block(s, r) => {
                    // for d in STEPS: a hidden variable holds the tuple, and a list is made of its elements
                    let ([TS { k: SX::Set(TE { k: TX::Local(l), .. }, t), .. }], TX::List(v)) = (&s[..], &mut r.k) else { return };
                    let items = match &t.k {
                        TX::Global { id, .. } => tables.get(id),
                        TX::Tuple(v) if v.iter().all(number) => Some(v),
                        _ => None,
                    };
                    let Some(items) = items else { return };
                    let part = |x: &TE| matches!(&x.k, TX::TupleGet(t, _) if matches!(t.k, TX::Local(m) if m == *l));
                    if v.iter().all(part) {
                        for x in v.iter_mut() {
                            let TX::TupleGet(_, k) = &x.k else { unreachable!() };
                            x.k = items[*k as usize].k.clone();
                        }
                        e.k = TX::List(std::mem::take(v));
                    }
                }
                _ => {}
            });
            self.insts[i].body.stmts = stmts;
        }
    }

    /// The numbers in the hidden list of `A, B, C = range(3)`
    fn range_items(&self, e: &TE, known: &HashMap<u32, TX>, tuples: &HashMap<LocalId, Vec<Option<TX>>>) -> Option<Vec<Option<TX>>> {
        let TX::Block(b, r) = &e.k else { return None };
        let [TS { k: SX::Set(TE { k: TX::Local(l), .. }, TE { k: TX::List(none), .. }), .. }, TS { k: SX::For(srcs, body, orelse), .. }] = &b[..] else { return None };
        let ([s], [TS { k: SX::Expr(TE { k: TX::Op("list.append", a), .. }), .. }]) = (&srcs[..], &body[..]) else { return None };
        let is = |e: &TE, v: LocalId| matches!(e.k, TX::Local(x) if x == v);
        if !none.is_empty() || !orelse.is_empty() || s.kind != Src::Range || !is(r, *l) || !is(&a[0], *l) || !is(&a[1], s.vars[0]) {
            return None;
        }
        let bound = |k: usize| if let Some(TX::Int(v)) = self.number(&s.e[k], known, tuples) { Some(v) } else { None };
        let (from, to, step) = (bound(0)?, bound(1)?, bound(2)?);
        let n = if step > 0 { (to - from + step - 1).div_euclid(step) } else if step < 0 { (from - to - step - 1).div_euclid(-step) } else { return None };
        (0..=256).contains(&n).then(|| (0..n).map(|k| Some(TX::Int(from + k * step))).collect())
    }

    fn short_text(&self, e: &TE, known: &HashMap<u32, TX>, tuples: &HashMap<LocalId, Vec<Option<TX>>>) -> Option<TX> {
        if self.t.sh(e.ty) != STR {
            return None;
        }
        let x = match &e.k {
            TX::Str(s) if s.len() <= 64 => return Some(e.k.clone()),
            TX::Global { id, .. } => known.get(id)?,
            TX::TupleGet(t, k) => match &t.k {
                TX::Local(l) => tuples.get(l)?.get(*k as usize)?.as_ref()?,
                _ => return None,
            },
            _ => return None,
        };
        matches!(x, TX::Str(_)).then(|| x.clone())
    }

    /// A tuple of up to four numbers, such as weights for the middle and the end of a game
    fn small_tuple(&self, e: &TE, known: &HashMap<u32, TX>, tuples: &HashMap<LocalId, Vec<Option<TX>>>) -> Option<TX> {
        let TX::Tuple(v) = &e.k else { return None };
        if v.len() > 4 {
            return None;
        }
        Some(TX::Tuple(v.iter().map(|x| Some(TE { k: self.number(x, known, tuples)?, ty: x.ty, sp: x.sp })).collect::<Option<_>>()?))
    }

    /// A tuple of numbers, or of such tuples
    fn table(&self, e: &TE, known: &HashMap<u32, TX>, tables: &HashMap<u32, Vec<TE>>, tuples: &HashMap<LocalId, Vec<Option<TX>>>) -> Option<TE> {
        let k = match &e.k {
            TX::Tuple(v) if v.len() <= 256 => {
                let part = |x: &TE| self.number(x, known, tuples).map(|k| TE { k, ty: x.ty, sp: x.sp }).or_else(|| self.table(x, known, tables, tuples));
                TX::Tuple(v.iter().map(part).collect::<Option<_>>()?)
            }
            TX::Global { id, .. } => TX::Tuple(tables.get(id)?.clone()),
            _ => return None,
        };
        Some(TE { k, ty: e.ty, sp: e.sp })
    }

    /// The value of an expression of type int, sized integer, float, f32 or bool, exactly as the program would compute it.
    fn number(&self, e: &TE, known: &HashMap<u32, TX>, tuples: &HashMap<LocalId, Vec<Option<TX>>>) -> Option<TX> {
        let (int, float) = (|t: Ty| self.t.sh(t) == INT, |t: Ty| self.t.sh(t) == FLOAT);
        if let (TyK::Int(k), false) = (self.t.k(self.t.sh(e.ty)), int(e.ty)) {
            return self.sized_number(e, *k, known, tuples);
        }
        if !int(e.ty) && !float(e.ty) && self.t.sh(e.ty) != F32 && self.t.sh(e.ty) != BOOL {
            return None;
        }
        let fits = |v: i128| i64::try_from(v).is_ok().then_some(TX::Int(v));
        match &e.k {
            TX::Int(v) if int(e.ty) => fits(*v),
            TX::Float(v) => Some(TX::Float(*v)),
            TX::Bool(b) => Some(TX::Bool(*b)),
            TX::Global { id, .. } => known.get(id).cloned(),
            TX::TupleGet(t, k) => match &t.k {
                TX::Local(l) => tuples.get(l)?.get(*k as usize)?.clone(),
                _ => None,
            },
            TX::Index(t, k) => match (&t.k, &k.k) {
                (TX::Local(l), TX::Int(k)) if *k >= 0 => tuples.get(l)?.get(*k as usize)?.clone(),
                _ => None,
            },
            TX::Neg(a) => match self.number(a, known, tuples)? {
                TX::Int(v) => fits(-v),
                TX::Float(v) => Some(TX::Float(-v)),
                _ => None,
            },
            TX::Num(a) => match self.number(a, known, tuples)? {
                TX::Int(v) if int(e.ty) => fits(v),
                TX::Int(v) if float(e.ty) => Some(TX::Float(v as f64)),
                TX::Float(v) if float(e.ty) => Some(TX::Float(v)),
                TX::Float(v) if self.t.sh(e.ty) == F32 => Some(TX::Float(v as f32 as f64)),
                _ => None,
            },
            TX::Bin(op, a, b) => {
                let (ta, tb) = (a.ty, b.ty);
                let (a, b) = (self.number(a, known, tuples)?, self.number(b, known, tuples)?);
                match (a, b) {
                    (TX::Int(a), TX::Int(b)) if int(e.ty) => fits(match op {
                        BinOp::Add => a + b,
                        BinOp::Sub => a - b,
                        BinOp::Mul => a * b,
                        BinOp::FloorDiv if b != 0 => a.div_euclid(b) - (b < 0 && a.rem_euclid(b) != 0) as i128,
                        BinOp::Shl if (0..62).contains(&b) => a << b,
                        BinOp::Shr if (0..62).contains(&b) => a >> b,
                        BinOp::Pow if (0..64).contains(&b) => a.checked_pow(b as u32)?,
                        _ => return None,
                    }),
                    (TX::Float(a), TX::Float(b)) if float(e.ty) && float(ta) && float(tb) => Some(TX::Float(match op {
                        BinOp::Add => a + b,
                        BinOp::Sub => a - b,
                        BinOp::Mul => a * b,
                        BinOp::Div if b != 0.0 => a / b,
                        _ => return None,
                    })),
                    _ => None,
                }
            }
            _ => None,
        }
    }
}

fn number(e: &TE) -> bool {
    matches!(e.k, TX::Int(_) | TX::Float(_) | TX::Bool(_))
}

impl Checker {
    /// The same for u8, u64 and so on: u64(0x0101) << 8. What does not fit is left to the program, which raises the error.
    fn sized_number(&self, e: &TE, k: IntK, known: &HashMap<u32, TX>, tuples: &HashMap<LocalId, Vec<Option<TX>>>) -> Option<TX> {
        let of = |x: &TE| match self.number(x, known, tuples)? {
            TX::Int(v) => Some(v),
            _ => None,
        };
        let v = match &e.k {
            TX::Int(v) => *v,
            TX::Global { id, .. } => return known.get(id).cloned(),
            TX::Num(a) => of(a)?,
            TX::Bin(op, a, b) => {
                let (a, b) = (of(a)?, of(b)?);
                match op {
                    BinOp::Add => a + b,
                    BinOp::Sub => a - b,
                    BinOp::Mul => a.checked_mul(b)?,
                    BinOp::And => a & b,
                    BinOp::Or => a | b,
                    BinOp::Xor => a ^ b,
                    BinOp::Shl if (0..k.bits() as i128).contains(&b) && a >= 0 => a << b,
                    BinOp::Shr if (0..k.bits() as i128).contains(&b) => a >> b,
                    _ => return None,
                }
            }
            _ => return None,
        };
        let (lo, hi) = k.range();
        (lo..=hi).contains(&v).then_some(TX::Int(v))
    }
}

/// Does the statement only compute and store plain values, without calling anything?
fn silent(s: &TS) -> bool {
    fn plain(e: &TE) -> bool {
        match &e.k {
            TX::Int(_) | TX::Float(_) | TX::Str(_) | TX::Bytes(_) | TX::Bool(_) | TX::None | TX::Local(_) | TX::Global { .. } | TX::MakeItem(..) => true,
            TX::Neg(a) | TX::Num(a) | TX::Some(a) | TX::TupleGet(a, _) => plain(a),
            TX::Bin(_, a, b) => plain(a) && plain(b),
            TX::Tuple(v) | TX::List(v) => v.iter().all(plain),
            _ => false,
        }
    }
    matches!(&s.k, SX::Set(_, v) if plain(v))
}

/// Does the statement only take a value out of a hidden list, or see whether it is as long as it is known to be?
fn unpacks(s: &TS, lists: &HashMap<LocalId, Vec<Option<TX>>>) -> bool {
    let len = |e: &TE| if let TX::Local(l) = e.k { lists.get(&l).map(|v| v.len() as i128) } else { None };
    match &s.k {
        SX::Set(_, TE { k: TX::Index(l, k), .. }) => matches!((len(l), &k.k), (Some(n), TX::Int(k)) if (0..n).contains(k)),
        SX::Expr(TE { k: TX::Op("unpack.check", v), .. }) => match (len(&v[0]), &v[1].k, &v[2].k) {
            (Some(n), TX::Int(want), TX::Bool(exact)) => n == *want || !exact && n > *want,
            _ => false,
        },
        _ => false,
    }
}

/// Calls `f` with every statement, also with those inside of expressions.
pub fn each_stmt(b: &mut [TS], f: &mut dyn FnMut(&mut TS)) {
    fn stmts(b: &mut [TS], f: &mut dyn FnMut(&mut TS)) {
        for s in b {
            f(s);
            match &mut s.k {
                SX::If(_, a, b) | SX::While(_, a, b) | SX::For(_, a, b) => {
                    stmts(a, f);
                    stmts(b, f);
                }
                SX::ParFor { body, .. } => stmts(body, f),
                SX::Arms(v) => v.iter_mut().for_each(|a| {
                    stmts(&mut a.binds, f);
                    stmts(&mut a.body, f);
                }),
                SX::Try { body, handlers, orelse, finally } => {
                    stmts(body, f);
                    handlers.iter_mut().for_each(|h| stmts(&mut h.body, f));
                    stmts(orelse, f);
                    stmts(finally, f);
                }
                SX::Block(b) => stmts(b, f),
                SX::Expr(_) | SX::Return(_) | SX::Raise(_) | SX::Yield(_) | SX::Set(..) | SX::Aug(..) | SX::Break | SX::Continue => {}
            }
        }
    }
    stmts(b, f);
    each_block(b, &mut |e| if let TX::Block(s, _) = &mut e.k { stmts(s, f) });
}

/// Calls `f` with every global variable to which some statement assigns, and with every `x := ...` of one.
pub fn each_target(b: &mut [TS], f: &mut dyn FnMut(&mut TE)) {
    each_stmt(b, &mut |s| if let SX::Set(p @ TE { k: TX::Global { .. }, .. }, _) | SX::Aug(p @ TE { k: TX::Global { .. }, .. }, ..) = &mut s.k { f(p) });
    each_block(b, &mut |e| if let TX::WalrusGlobal(..) = e.k { f(e) });
}

/// Calls `f` with every statement at any depth, also inside of expressions.
pub fn each_statement(b: &mut [TS], f: &mut dyn FnMut(&mut TS)) {
    fn stmts(b: &mut [TS], f: &mut dyn FnMut(&mut TS)) {
        for s in b {
            f(s);
            match &mut s.k {
                SX::If(_, a, b) | SX::While(_, a, b) | SX::For(_, a, b) => {
                    stmts(a, f);
                    stmts(b, f);
                }
                SX::ParFor { body, .. } | SX::Block(body) => stmts(body, f),
                SX::Arms(v) => v.iter_mut().for_each(|a| {
                    stmts(&mut a.binds, f);
                    stmts(&mut a.body, f);
                }),
                SX::Try { body, handlers, orelse, finally } => {
                    stmts(body, f);
                    handlers.iter_mut().for_each(|h| stmts(&mut h.body, f));
                    stmts(orelse, f);
                    stmts(finally, f);
                }
                _ => {}
            }
        }
    }
    stmts(b, f);
    each_block(b, &mut |e| if let TX::Block(s, _) = &mut e.k {
        stmts(s, f);
    });
}

/// Every expression in these statements, the parts before the whole
pub fn each_block(b: &mut [TS], f: &mut dyn FnMut(&mut TE)) {
    each_root(b, &mut |e| each(e, f));
}
fn each(e: &mut TE, f: &mut dyn FnMut(&mut TE)) {
    each_part(e, &mut |x| each(x, f));
    f(e);
}
/// The expressions of these statements and of those in them, without their parts; except for global variables that are assigned to
pub fn each_root(b: &mut [TS], f: &mut dyn FnMut(&mut TE)) {
    for s in b {
        match &mut s.k {
            SX::Expr(e) | SX::Return(Some(e)) | SX::Raise(Some(e)) | SX::Yield(e) => f(e),
            SX::Set(a, b) | SX::Aug(a, _, b) => {
                if !matches!(a.k, TX::Global { .. }) {
                    f(a);
                }
                f(b);
            }
            SX::If(c, a, b) | SX::While(c, a, b) => {
                f(c);
                each_root(a, f);
                each_root(b, f);
            }
            SX::For(src, a, b) => {
                src.iter_mut().flat_map(|s| &mut s.e).for_each(|e| f(e));
                each_root(a, f);
                each_root(b, f);
            }
            SX::ParFor { lo, hi, body, .. } => {
                f(lo);
                f(hi);
                each_root(body, f);
            }
            SX::Arms(v) => {
                for a in v {
                    f(&mut a.cond);
                    each_root(&mut a.binds, f);
                    a.guard.iter_mut().for_each(|g| f(g));
                    each_root(&mut a.body, f);
                }
            }
            SX::Try { body, handlers, orelse, finally } => {
                each_root(body, f);
                handlers.iter_mut().for_each(|h| each_root(&mut h.body, f));
                each_root(orelse, f);
                each_root(finally, f);
            }
            SX::Block(b) => each_root(b, f),
            SX::Return(None) | SX::Raise(None) | SX::Break | SX::Continue => {}
        }
    }
}
/// The direct parts of an expression, in the order in which they are evaluated
pub fn each_part(e: &mut TE, f: &mut dyn FnMut(&mut TE)) {
    match &mut e.k {
        TX::EnvGet(a, ..) | TX::Num(a) | TX::Some(a) | TX::Unwrap(a, _) | TX::IsNone(a) | TX::Cast(a, _) | TX::ItemFn(a, _) | TX::ItemFnLater(a, _) | TX::Inv(a) | TX::Not(a)
        | TX::Truthy(a) | TX::VariantIs(a, _) | TX::VariantField(a, ..) | TX::Field(a, ..) | TX::TupleGet(a, _) | TX::Walrus(_, a) | TX::WalrusGlobal(_, a) | TX::Spawn(a)
        | TX::IsInst(a, _) | TX::Neg(a) => f(a),
        TX::Bin(_, a, b) | TX::Cmp(_, a, b) | TX::And(a, b) | TX::Or(a, b) | TX::Coalesce(a, b) | TX::Index(a, b) => {
            f(a);
            f(b);
        }
        TX::Cond(a, b, c) => {
            f(a);
            f(b);
            f(c);
        }
        TX::List(v) | TX::Tuple(v) | TX::Set(v) | TX::Call(_, v) | TX::CallVirt(_, v) | TX::CallExtern(_, v) | TX::Variant(_, v) | TX::Op(_, v) | TX::MakeItem(_, v) => {
            v.iter_mut().for_each(|e| f(e))
        }
        TX::New(_, v, d) => {
            v.iter_mut().for_each(|e| f(e));
            d.iter_mut().for_each(|x| f(&mut x.1));
        }
        TX::Dict(v) => v.iter_mut().for_each(|(a, b)| {
            f(a);
            f(b);
        }),
        TX::Block(s, r) => {
            each_root(s, f);
            f(r);
        }
        TX::CallItem(_, a, v) | TX::CallFn(a, v) => {
            f(a);
            v.iter_mut().for_each(|e| f(e));
        }
        TX::Slice(a, p) => {
            f(a);
            p.iter_mut().flatten().for_each(|e| f(e));
        }
        TX::FStr(p) => {
            for x in p {
                if let FP::Val(v, _, s) = x {
                    f(v);
                    s.iter_mut().for_each(|s| f(s));
                }
            }
        }
        TX::Int(_) | TX::Float(_) | TX::Str(_) | TX::Bytes(_) | TX::Bool(_) | TX::None | TX::Local(_) | TX::Global { .. } | TX::SelfItem => {}
    }
}
