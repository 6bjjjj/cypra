//! The same sum of products for one list and many others, or for many lists and many others:
//!
//!     def dot(a: list[float], b: list[float]) -> float:
//!         s = 0.0
//!         for x, y in zip(a, b): s += x * y               (or: for k in range(len(a)): s += a[k] * b[k])
//!         return s
//!
//!     [dot(row, column) for column in columns]
//!     [[dot(row, column) for column in columns] for row in a]           (or: dot(a[i], column) ... for i in range(first, last))
//!
//! Each addition has to wait for the one before it, but different sums need not wait for one another. A call of cy_dots_* (runtime/dots.c), which
//! calculates many sums at once, goes in front of the loop. Every sum gets the same additions in the same order, so the results are the same to
//! the last bit. When the lists are short or their lengths differ, nothing has happened and the loops run and raise what there is to raise.
use super::*;
use crate::ast::BinOp;

/// Fewer sums or shorter ones do not make up for the copies.
const LISTS: i64 = 8;
const LONG: i64 = 16;

/// Which lists a sum goes through: to the end of the shorter one, or as far as the parameter reaches (the other one must not be shorter)
#[derive(PartialEq)]
enum Reach {
    Shorter,
    Of(LocalId),
}
struct Dot {
    first: f64,
    reach: Reach,
}

impl Gen<'_> {
    /// C code that tries the kernel; like that of `row_product` it ends inside of `if (it did not work) {`.
    pub fn many_sums(&mut self, s: &LoopSrc, b: &[TS]) -> Option<String> {
        if self.f.gen || self.f.card || self.f.rows > 0 || self.opt.trace || switches::off("dots") {
            return None;
        }
        let facts = std::mem::take(&mut self.f.facts);
        let r = self.many_sums_(s, b);
        self.f.facts = facts;
        r
    }
    fn many_sums_(&mut self, s: &LoopSrc, b: &[TS]) -> Option<String> {
        let (out, item) = appended(b)?;
        // for each list of rows a new list, or only one
        let (list, src, call) = match &item.k {
            TX::Block(b, r) => {
                let [TS { k: SX::Set(TE { k: TX::Local(new), .. }, TE { k: TX::List(none), .. }), .. }, TS { k: SX::For(srcs, inner, e), .. }] = &b[..] else { return None };
                let ([one], TX::Local(r), (to, call)) = (&srcs[..], &r.k, appended(inner)?) else { return None };
                if !none.is_empty() || !e.is_empty() || r != new || to.k_local() != Some(*new) {
                    return None;
                }
                (Some(*new), one, call)
            }
            _ => (None, s, item),
        };
        let (Src::List, [column]) = (src.kind, &src.vars[..]) else { return None };
        let TX::Call(f, args) = &call.k else { return None };
        let [x, y] = &args[..] else { return None };
        // the list that stays the same while the inner loop runs, and its number as a parameter
        let (row, place) = match (x.k_local() == Some(*column), y.k_local() == Some(*column)) {
            (false, true) => (x, 0),
            (true, false) => (y, 1),
            _ => return None,
        };
        let dot = self.dot(*f)?;
        let out_l = out.k_local()?;
        let mut written: HashSet<LocalId> = [*column, out_l].into_iter().chain(list).collect();
        let counter = match list {
            Some(_) => Some(*s.vars.first()?),
            None => None,
        };
        written.extend(counter);
        if written.len() != 2 + 2 * list.is_some() as usize || *column == u32::MAX || counter == Some(u32::MAX) {
            return None;
        }
        if written.iter().any(|l| self.f.locals[*l as usize].store != Store::Plain || self.f.esc.contains(l) || self.is_joined(*l)) || self.fills_own(out) {
            return None;
        }
        let float = self.float_rows(src.e[0].ty)?;
        let TyK::List(sums) = self.k(call_list(out, item, list.is_some())) else { return None };
        let same = |t: Ty| matches!((self.k(t), float), (TyK::F64, "f64") | (TyK::F32, "f32"));
        if !same(sums) || !same(call.ty) || !matches!(self.k(row.ty), TyK::List(t) if same(t)) || !self.fixed(&src.e[0], &written) {
            return None;
        }
        let n = self.id();
        // where the rows are, from lo to hi - 1
        let (rows, mut test) = match (&row.k, list) {
            (TX::Local(l), Some(_)) if Some(*l) == counter && s.kind == Src::List && s.vars.len() == 1 && self.fixed(&s.e[0], &written) => {
                (format!("const i64 lo{n} = 0; {}* const a{n} = {}; const i64 hi{n} = CY_LEN(a{n}); void* const* const ad{n} = (void*)a{n}->data;", self.tname(s.e[0].ty), self.ex(&s.e[0])), String::new())
            }
            (TX::Index(m, i), Some(_)) if i.k_local().is_some() && i.k_local() == counter && self.counting(s) == counter && matches!(self.k(m.ty), TyK::List(_)) && self.fixed(m, &written) => {
                let (lo, hi) = (self.early(&s.e[0], &written)?, self.early(&s.e[1], &written)?);
                (format!("const i64 lo{n} = {lo}, hi{n} = {hi}; {}* const a{n} = {}; void* const* const ad{n} = (void*)a{n}->data;", self.tname(m.ty), self.ex(m)), format!("lo{n} >= 0 && hi{n} <= CY_LEN(a{n}) && "))
            }
            (TX::Index(m, i), None) if matches!(self.k(m.ty), TyK::List(_)) && matches!(i.k, TX::Local(_)) && self.fixed(m, &written) && self.fixed(i, &written) => {
                (format!("const i64 lo{n} = {}, hi{n} = lo{n} + 1; {}* const a{n} = {}; void* const* const ad{n} = (void*)a{n}->data;", self.ex(i), self.tname(m.ty), self.ex(m)), format!("lo{n} >= 0 && hi{n} <= CY_LEN(a{n}) && "))
            }
            (_, None) if self.fixed(row, &written) => (format!("const i64 lo{n} = 0, hi{n} = 1; void* const a{n} = {}; void* const* const ad{n} = &a{n};", self.ex(row)), String::new()),
            _ => return None,
        };
        let whole = match dot.reach {
            Reach::Shorter => 0,
            Reach::Of(p) if p == place => 1,
            Reach::Of(_) => 2,
        };
        let (o_, on, yn, y) = (self.ex(out), self.tname(out.ty), self.tname(src.e[0].ty), self.ex(&src.e[0]));
        let mut o = format!("{{\nbool q{n} = false;\n{{ {rows}\n{yn}* const y{n} = {y}; const i64 m{n} = CY_LEN(y{n});\n");
        // the list that grows must not be one of those that are read
        write!(test, "(void*){o_} != (void*)a{n} && (void*){o_} != (void*)y{n}").unwrap();
        if list.is_none() {
            write!(test, " && CY_LEN({o_}) == 0").unwrap();
        }
        writeln!(o, "if (hi{n} > lo{n} && m{n} >= {LISTS} && CY_LEN(y{n}->data[0]) >= {LONG} && {test}) {{").unwrap();
        writeln!(o, "const i64 r{n} = hi{n} - lo{n}, n{n} = cy_dots_len({o_}, ad{n} + lo{n}, r{n}, y{n}->data, m{n}, {whole});\nif (n{n} >= {LONG}) {{").unwrap();
        let first = self.ex(&TE { k: TX::Float(dot.first), ty: call.ty, sp: call.sp });
        let col = self.var(*column);
        if let Some(l) = list {
            let (ln, l) = (self.tname(item.ty), self.var(l));
            writeln!(o, "const i64 at{n} = CY_LEN({o_}); {on}_reserve({o_}, at{n} + r{n});\nfor (i64 k{n} = 0; k{n} < r{n}; k{n}++) {{ {l} = {ln}_unset(m{n}, NULL); {on}_push({o_}, {l}); }}").unwrap();
            writeln!(o, "cy_dots_{float}({o_}->data + at{n}, ad{n} + lo{n}, r{n}, y{n}->data, m{n}, n{n}, {first});").unwrap();
            let c = self.var(counter?);
            if s.kind == Src::List { writeln!(o, "{c} = a{n}->data[hi{n} - 1];") } else { writeln!(o, "{c} = hi{n} - 1;") }.unwrap();
        } else {
            writeln!(o, "{on}_reserve({o_}, m{n}); CY_SET_LEN({o_}, m{n}); void* const x{n} = {o_};\ncy_dots_{float}(&x{n}, ad{n} + lo{n}, 1, y{n}->data, m{n}, n{n}, {first});").unwrap();
        }
        writeln!(o, "{col} = y{n}->data[m{n} - 1]; q{n} = true; }} }} }}").unwrap();
        self.look_again(&mut o, out_l);
        writeln!(o, "if (!q{n}) {{").unwrap();
        Some(o)
    }

    /// Is this function such a sum of its two parameters, and nothing else?
    fn dot(&self, f: InstId) -> Option<Dot> {
        let x = &self.c.insts[f as usize];
        if x.is_gen || x.item.is_some() || x.self_ty.is_some() || x.params.len() != 2 || x.body.locals.iter().any(|l| l.store != Store::Plain || l.flag) {
            return None;
        }
        let [TS { k: SX::Set(s, TE { k: TX::Float(first), .. }), .. }, TS { k: SX::For(srcs, b, e), .. }, TS { k: SX::Return(Some(r)), .. }] = &x.body.stmts[..] else { return None };
        let s = s.k_local()?;
        let [add] = &b[..] else { return None };
        let product = match &add.k {
            SX::Aug(t, BinOp::Add, p) if t.k_local() == Some(s) => p,
            SX::Set(t, TE { k: TX::Bin(BinOp::Add, l, p), .. }) if t.k_local() == Some(s) && l.k_local() == Some(s) => &**p,
            _ => return None,
        };
        let TX::Bin(BinOp::Mul, u, v) = &product.k else { return None };
        if s < 2 || r.k_local() != Some(s) || !e.is_empty() || !self.c.t.is_float(product.ty) {
            return None;
        }
        let both = |x: Option<LocalId>, y: Option<LocalId>| matches!((x, y), (Some(0), Some(1)) | (Some(1), Some(0)));
        let reach = match &srcs[..] {
            [p, q] => {
                let ([i], [j]) = (&p.vars[..], &q.vars[..]) else { return None };
                let used = (u.k_local()?, v.k_local()?);
                if p.kind != Src::List || q.kind != Src::List || !both(p.e[0].k_local(), q.e[0].k_local()) || i == j || *i < 2 || *j < 2 || *i == s || *j == s || (used != (*i, *j) && used != (*j, *i)) {
                    return None;
                }
                Reach::Shorter
            }
            [p] => {
                let (Src::Range, [k], [lo, hi, step]) = (p.kind, &p.vars[..], &p.e[..]) else { return None };
                let (TX::Int(0), TX::Op("len", of), TX::Int(1)) = (&lo.k, &hi.k, &step.k) else { return None };
                let (TX::Index(l, i), TX::Index(m, j)) = (&u.k, &v.k) else { return None };
                let of = of[0].k_local().filter(|of| *of < 2)?;
                if *k < 2 || *k == s || i.k_local() != Some(*k) || j.k_local() != Some(*k) || !both(l.k_local(), m.k_local()) {
                    return None;
                }
                Reach::Of(of)
            }
            _ => return None,
        };
        Some(Dot { first: *first, reach })
    }
}

/// `list.append(x)` as all of a body
fn appended(b: &[TS]) -> Option<(&TE, &TE)> {
    let [TS { k: SX::Expr(TE { k: TX::Op("list.append", v), .. }), .. }] = b else { return None };
    let [list, x] = &v[..] else { return None };
    Some((list, x))
}
/// The type of the list that gets the sums
fn call_list(out: &TE, item: &TE, lists: bool) -> Ty { if lists { item.ty } else { out.ty } }

impl TE {
    fn k_local(&self) -> Option<LocalId> { if let TX::Local(l) = self.k { Some(l) } else { None } }
}
