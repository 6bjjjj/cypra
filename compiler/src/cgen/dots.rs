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
//! or any other value that comes from a row and a column: tables.rs looks at what is calculated, proves that the values are independent of one another and
//! writes the code for them. The sum of the products has a kernel, however it is written.
//!
//! Each addition has to wait for the one before it, but different sums need not wait for one another. A call of cy_dots_* (runtime/dots.c), which
//! calculates many sums at once, goes in front of the loop. Every sum gets the same additions in the same order, so the results are the same to
//! the last bit. When the lists are short or their lengths differ, nothing has happened and the loops run and raise what there is to raise.
use super::*;
use crate::ast::BinOp;

/// Fewer sums or shorter ones do not make up for the copies.
const LISTS: i64 = 8;
const LONG: i64 = 16;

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
        let (list, src, call) = match new_list(item) { Some((new, one, call)) => (Some(new), one, call), None => (None, s, item) };
        let (Src::List, [column]) = (src.kind, &src.vars[..]) else { return None };
        // tables.rs proves that the values have nothing to do with one another, whatever they are; `row` is the list that stays the same for a row of them
        let (value, row) = self.table_value(call, *column)?;
        // the sum of the products has a kernel
        let first = if switches::off("products") { None } else { self.sum_of_products(&value) };
        let out_l = out.k_local()?;
        let mut written: HashSet<LocalId> = [*column, out_l].into_iter().chain(list).collect();
        let counter = match list {
            Some(_) => Some(*s.vars.first()?),
            None => None,
        };
        written.extend(counter);
        if value.around.iter().any(|l| written.contains(l) || self.f.locals[*l as usize].store != Store::Plain || self.f.esc.contains(l)) { return None; }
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
        // The other arguments are worked out once, in front of all values. A list that they look at may be the one that grows, under another name: `[value(r, c, len(same)) for c in cols]`.
        let (mut looks, mut plain): (Vec<&TE>, bool) = (vec![], true);
        for (_, e) in &value.others {
            each_part(e, &mut |x| match &x.k {
                TX::Call(..) | TX::CallVirt(..) | TX::CallFn(..) | TX::CallItem(..) | TX::CallExtern(..) | TX::Spawn(_) | TX::Block(..) | TX::Walrus(..) | TX::WalrusGlobal(..) => plain = false,
                _ if matches!(self.k(x.ty), TyK::List(_)) => looks.push(x),
                _ => {}
            });
        }
        if !plain { return None; }
        for x in looks {
            if !self.may_be_same(out, x) { continue; }
            if !matches!(x.k, TX::Local(_)) || !self.fixed(x, &written) { return None; }
            write!(test, "(void*){} != (void*){} && ", self.ex(out), self.ex(x)).unwrap();
        }
        let whole = value.reach;
        let (o_, on, yn, y) = (self.ex(out), self.tname(out.ty), self.tname(src.e[0].ty), self.ex(&src.e[0]));
        let mut o = format!("{{\nbool q{n} = false;\n{{ {rows}\n{yn}* const y{n} = {y}; const i64 m{n} = CY_LEN(y{n});\n");
        // the list that grows must not be one of those that are read
        write!(test, "(void*){o_} != (void*)a{n} && (void*){o_} != (void*)y{n}").unwrap();
        if list.is_none() {
            write!(test, " && CY_LEN({o_}) == 0").unwrap();
        }
        writeln!(o, "if (hi{n} > lo{n} && m{n} >= {LISTS} && CY_LEN(y{n}->data[0]) >= {LONG} && {test}) {{").unwrap();
        writeln!(o, "const i64 r{n} = hi{n} - lo{n}, n{n} = cy_dots_len({o_}, ad{n} + lo{n}, r{n}, y{n}->data, m{n}, {whole});\nif (n{n} >= {LONG}) {{").unwrap();
        let first = first.map(|v| self.ex(&TE { k: TX::Float(v), ty: call.ty, sp: call.sp }));
        let mut table = |g: &mut Self, rows: &str, to: &dyn Fn(&str) -> String| g.write_table(&value, float, &format!("(ad{n} + lo{n})"), rows, &format!("y{n}->data"), &format!("m{n}"), &format!("n{n}"), to);
        let col = self.var(*column);
        if let Some(l) = list {
            let (ln, l) = (self.tname(item.ty), self.var(l));
            writeln!(o, "const i64 at{n} = CY_LEN({o_}); {on}_reserve({o_}, at{n} + r{n});\nfor (i64 k{n} = 0; k{n} < r{n}; k{n}++) {{ {l} = {ln}_unset(m{n}, NULL); {on}_push({o_}, {l}); }}").unwrap();
            if let Some(first) = &first { writeln!(o, "cy_dots_{float}({o_}->data + at{n}, ad{n} + lo{n}, r{n}, y{n}->data, m{n}, n{n}, {first});").unwrap(); }
            else { o += &table(self, &format!("r{n}"), &|r| format!("({float}*){o_}->data[at{n} + {r}]->data"))?; }
            let c = self.var(counter?);
            if s.kind == Src::List { writeln!(o, "{c} = a{n}->data[hi{n} - 1];") } else { writeln!(o, "{c} = hi{n} - 1;") }.unwrap();
        } else {
            writeln!(o, "{on}_reserve({o_}, m{n}); CY_SET_LEN({o_}, m{n});").unwrap();
            if let Some(first) = &first { writeln!(o, "{{ void* const x{n} = {o_}; cy_dots_{float}(&x{n}, ad{n} + lo{n}, 1, y{n}->data, m{n}, n{n}, {first}); }}").unwrap(); }
            else { o += &table(self, "1", &|_| format!("({float}*){o_}->data"))?; }
        }
        writeln!(o, "{col} = y{n}->data[m{n} - 1]; q{n} = true; }} }} }}").unwrap();
        self.look_again(&mut o, out_l);
        writeln!(o, "if (!q{n}) {{").unwrap();
        Some(o)
    }
}

/// `f` for `e` and everything inside of it
fn each_part<'a>(e: &'a TE, f: &mut dyn FnMut(&'a TE)) {
    f(e);
    let mut kids: Vec<*const TE> = vec![];
    super::stmts::walk_expr(e, &mut |x| kids.push(x), &mut |_| {});
    // SAFETY: parts of `e`
    for k in kids { each_part(unsafe { &*k }, f); }
}
/// A new list, the loop that fills it, and what it appends: `[x for ... in ...]`
fn new_list(item: &TE) -> Option<(LocalId, &LoopSrc, &TE)> {
    let TX::Block(b, r) = &item.k else { return None };
    let [TS { k: SX::Set(TE { k: TX::Local(new), .. }, TE { k: TX::List(none), .. }), .. }, TS { k: SX::For(srcs, inner, e), .. }] = &b[..] else { return None };
    let ([one], (to, x)) = (&srcs[..], appended(inner)?) else { return None };
    (none.is_empty() && e.is_empty() && r.k_local() == Some(*new) && to.k_local() == Some(*new)).then_some((*new, one, x))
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
