//! Matrix products on lists of lists, the way they are written in Python:
//!
//!     for i in range(n):                          for i in range(n):
//!         for k in range(m):                          for j in range(p):
//!             x = a[i][k]                                 s = 0.0
//!             for j in range(p):                          for k in range(m): s += a[i][k] * b[k][j]
//!                 c[i][j] += x * b[k][j]                  c[i][j] = s
//!
//! with the loops in any order, a or b transposed, and rows that are kept in variables (`row = a[i]`). A call of the matrix kernel goes in
//! front of the loops. It gives the same results to the last bit, because every element receives the same additions in the same order. When
//! a row is too short or is used twice it does nothing, and the loops run and raise what there is to raise.
use super::nest::uses;
use super::*;
use crate::ast::BinOp;

/// `m[row][col]`, seen through variables that hold a row or the element
struct Cell<'a> {
    matrix: &'a TE,
    row: LocalId,
    col: LocalId,
}

/// The nest without its loops
struct Parts<'a> {
    loops: Vec<(&'a LoopSrc, LocalId)>,
    /// Variables that are set on the way in, with their values
    names: Vec<(LocalId, &'a TE)>,
    x: &'a TE,
    product: &'a TE,
    /// The variable of a sum, and its first value
    sum: Option<(&'a TE, f64)>,
}

impl Gen<'_> {
    /// C code that tries the kernel; it ends inside of `if (it did not work) {`, and the caller adds the loops and two closing braces.
    pub fn row_product(&mut self, s: &LoopSrc, b: &[TS]) -> Option<String> {
        if self.f.gen || self.f.rows > 0 {
            return None;
        }
        // limits of inner loops are evaluated in front of all loops, where the facts about them need not be true
        let facts = std::mem::take(&mut self.f.facts);
        let r = self.row_product_(s, b);
        self.f.facts = facts;
        r
    }
    fn row_product_(&mut self, s: &LoopSrc, b: &[TS]) -> Option<String> {
        let p = self.row_parts(s, b)?;
        let vars: Vec<LocalId> = p.loops.iter().map(|l| l.1).collect();
        let mut written: HashSet<LocalId> = vars.iter().chain(p.names.iter().map(|n| &n.0)).copied().collect();
        if written.len() != 3 + p.names.len() {
            return None;
        }
        if let Some((TE { k: TX::Local(t), .. }, _)) = p.sum {
            if !written.insert(*t) {
                return None;
            }
        }
        if written.iter().any(|l| self.f.locals[*l as usize].store != Store::Plain || self.f.esc.contains(l)) {
            return None;
        }
        let TX::Bin(BinOp::Mul, f, g) = &p.product.k else { return None };
        let mut seen = HashSet::new();
        let x = self.cell(p.x, &p.names, &mut seen)?;
        let (f, g) = (self.cell(f, &p.names, &mut seen)?, self.cell(g, &p.names, &mut seen)?);
        // a variable that has nothing to do with the product could raise an error of its own
        if p.names.iter().any(|n| !seen.contains(&n.0)) || ![&x, &f, &g].iter().all(|c| self.fixed(c.matrix, &written)) {
            return None;
        }
        let float = self.float_rows(x.matrix.ty).filter(|t| self.float_rows(f.matrix.ty) == Some(t) && self.float_rows(g.matrix.ty) == Some(t))?;
        let (r, c) = (x.row, x.col);
        let k = *vars.iter().find(|v| **v != r && **v != c)?;
        if r == c || !vars.contains(&r) || !vars.contains(&c) {
            return None;
        }
        // a holds r and k, y holds k and c; `true`: transposed
        let turned = |m: &Cell, outer: LocalId, inner: LocalId| if (m.row, m.col) == (outer, inner) { Some(false) } else if (m.row, m.col) == (inner, outer) { Some(true) } else { None };
        let (a, at, y, yt) = match (turned(&f, r, k), turned(&g, k, c)) {
            (Some(at), Some(yt)) => (f, at, g, yt),
            _ => {
                let (at, yt) = (turned(&g, r, k)?, turned(&f, k, c)?);
                (g, at, f, yt)
            }
        };
        let n = self.id();
        let mut o = format!("{{\nbool q{n} = false;\n");
        let (mut low, mut high, mut some) = (HashMap::new(), HashMap::new(), vec![]);
        for (i, (s, v)) in p.loops.iter().enumerate() {
            let (lo, hi) = (self.early(&s.e[0], &written)?, self.early(&s.e[1], &written)?);
            writeln!(o, "const i64 l{n}_{i} = {lo}, h{n}_{i} = {hi};").unwrap();
            some.push(format!("l{n}_{i} >= 0 && h{n}_{i} > l{n}_{i}"));
            low.insert(*v, format!("l{n}_{i}"));
            high.insert(*v, format!("h{n}_{i}"));
        }
        let size: Vec<String> = (0..3).map(|i| format!("(f64)(h{n}_{i} - l{n}_{i})")).collect();
        let first = match p.sum {
            Some((_, v)) => format!("&(const {float}){{{}}}", self.ex(&TE { k: TX::Float(v), ty: p.product.ty, sp: p.product.sp })),
            None => "0".into(),
        };
        let (xm, am, ym) = (self.ex(x.matrix), self.ex(a.matrix), self.ex(y.matrix));
        writeln!(o, "if ({} && {} >= 4096) q{n} = cy_gemm_rows_{float}({xm}, {}, {}, {}, {}, {am}, {}, {}, {at}, {ym}, {yt}, {first});", some.join(" && "), size.join(" * "), low[&r], high[&r], low[&c], high[&c], low[&k], high[&k]).unwrap();
        // the variables keep the values that the loops would leave in them
        writeln!(o, "if (q{n}) {{").unwrap();
        for v in &vars {
            let name = self.var(*v);
            writeln!(o, "{name} = {} - 1;", high[v]).unwrap();
        }
        for (l, v) in &p.names {
            let (name, value) = (self.var(*l), self.ex(v));
            writeln!(o, "{name} = {value};").unwrap();
        }
        if let Some((t, _)) = p.sum {
            let (name, value) = (self.ex(t), self.ex(p.x));
            writeln!(o, "{name} = {value};").unwrap();
        }
        o.push_str("} else {\n");
        Some(o)
    }

    fn row_parts<'a>(&self, s: &'a LoopSrc, b: &'a [TS]) -> Option<Parts<'a>> {
        let mut loops = vec![(s, self.counting(s)?)];
        let (mut names, mut body): (Vec<(LocalId, &TE)>, &[TS]) = (vec![], b);
        let mut sum = None;
        loop {
            while let [TS { k: SX::Set(TE { k: TX::Local(l), .. }, v), .. }, rest @ ..] = body {
                if rest.is_empty() {
                    break;
                }
                names.push((*l, v));
                body = rest;
            }
            match body {
                [TS { k: SX::For(srcs, inner, e), .. }, tail @ ..] if e.is_empty() && loops.len() < 3 => {
                    let [one] = &srcs[..] else { return None };
                    loops.push((one, self.counting(one)?));
                    body = inner;
                    if let [TS { k: SX::Set(x, t), .. }] = tail {
                        // s = 0.0 stands right in front of the innermost loop, x[..] = s right behind it
                        let (l, v) = names.pop()?;
                        let (TX::Local(t1), TX::Float(first), 3) = (&t.k, &v.k, loops.len()) else { return None };
                        if *t1 != l {
                            return None;
                        }
                        sum = Some((x, t, *first));
                    } else if !tail.is_empty() {
                        return None;
                    }
                }
                [TS { k: last, .. }] if loops.len() == 3 => {
                    // x += p, or x = x + p
                    let (x, product) = match last {
                        SX::Aug(x, BinOp::Add, p) => (x, p),
                        SX::Set(x, TE { k: TX::Bin(BinOp::Add, l, p), .. }) if self.nest_key(x).is_some() && self.nest_key(x) == self.nest_key(l) => (x, &**p),
                        _ => return None,
                    };
                    return Some(match sum {
                        Some((target, t, first)) if matches!((&x.k, &t.k), (TX::Local(a), TX::Local(b)) if a == b) => Parts { loops, names, x: target, product, sum: Some((t, first)) },
                        Some(_) => return None,
                        None => Parts { loops, names, x, product, sum: None },
                    });
                }
                _ => return None,
            }
        }
    }

    fn cell<'a>(&self, e: &'a TE, names: &[(LocalId, &'a TE)], seen: &mut HashSet<LocalId>) -> Option<Cell<'a>> {
        let mut follow = |mut e: &'a TE| {
            while let TX::Local(l) = &e.k {
                let Some((_, v)) = names.iter().find(|n| n.0 == *l) else { break };
                seen.insert(*l);
                e = v;
            }
            e
        };
        let TX::Index(row, col) = &follow(e).k else { return None };
        let TX::Index(matrix, at) = &follow(row).k else { return None };
        let (TX::Local(row), TX::Local(col)) = (&at.k, &col.k) else { return None };
        Some(Cell { matrix: follow(matrix), row: *row, col: *col })
    }

    pub(super) fn float_rows(&self, t: Ty) -> Option<&'static str> {
        let TyK::List(rows) = self.k(t) else { return None };
        let TyK::List(e) = self.k(rows) else { return None };
        match self.k(e) {
            TyK::F32 => Some("f32"),
            TyK::F64 => Some("f64"),
            _ => None,
        }
    }

    /// The same object during the whole nest, which only writes to `written` and to numbers in lists?
    pub(super) fn fixed(&self, e: &TE, written: &HashSet<LocalId>) -> bool {
        match &e.k {
            TX::Local(l) => self.f.locals[*l as usize].store == Store::Plain && !written.contains(l),
            TX::Global { checked, .. } => !checked,
            TX::Field(b, ..) => self.fixed(b, written),
            _ => false,
        }
    }

    /// The bound of a loop as it will be when the loop starts; it must not depend on the nest, and must not raise.
    pub(super) fn early(&mut self, e: &TE, written: &HashSet<LocalId>) -> Option<String> {
        if written.iter().any(|v| uses(e, *v)) {
            return None;
        }
        match &e.k {
            TX::Int(_) => Some(self.ex(e)),
            TX::Local(_) | TX::Global { .. } | TX::Field(..) if self.fixed(e, written) => Some(self.ex(e)),
            TX::Op("len", a) => match &a[0].k {
                // len(b[0]) of a matrix without rows is an error, but the loops may never ask for it
                TX::Index(m, i) if matches!(i.k, TX::Int(0)) && matches!(self.k(m.ty), TyK::List(_)) && matches!(self.k(a[0].ty), TyK::List(_)) && self.fixed(m, written) => {
                    let m = self.ex(m);
                    Some(format!("(CY_LEN({m}) > 0 ? CY_LEN({m}->data[0]) : 0)"))
                }
                _ if matches!(self.k(a[0].ty), TyK::List(_)) && self.fixed(&a[0], written) => Some(self.ex(e)),
                _ => None,
            },
            _ => None,
        }
    }
}
