//! Three loops that multiply two matrices on the graphics card, as one writes them in the first lesson:
//!     parallel for i in range(n):
//!         for j in range(m):
//!             s = 0.0
//!             for k in range(inner): s += a[i, k] * b[k, j]
//!             c[i, j] = s
//! Every product needs two numbers from memory that way. gpu.cyp has a way (for `a @ b`) in which one number that is fetched serves many products, and which adds up the
//! numbers of each element in the same order. So the loop becomes `if not gpu._product(a, b, c, n, m, inner): the loop`. _product looks at the shapes while the program
//! runs, and does nothing when they are not those of a product, when two of the arrays are the same memory, or when this card does not have that way.
use super::*;

struct Product<'a> {
    arrays: [&'a Expr; 3],
    sizes: [&'a Expr; 3],
}

fn name(e: &Expr) -> Option<&str> {
    if let EK::Name(n) = &e.kind { Some(n) } else { None }
}
/// range(n) or range(0, n)
fn upto(e: &Expr) -> Option<&Expr> {
    let EK::Call(f, a) = &e.kind else { return None };
    if plain_name(name(f)?) != "range" || a.iter().any(|x| x.name.is_some() || x.star) {
        return None;
    }
    match &a[..] {
        [n] => Some(&n.value),
        [z, n] if matches!(z.value.kind, EK::Int(0)) => Some(&n.value),
        _ => None,
    }
}
/// a[i, k]: the array and both names
fn place(e: &Expr) -> Option<(&Expr, &str, &str)> {
    let EK::Index(a, i) = &e.kind else { return None };
    let i = if let EK::Paren(x) = &i.kind { x } else { i };
    let EK::Tuple(v) = &i.kind else { return None };
    let [x, y] = &v[..] else { return None };
    name(a)?;
    Some((a, name(x)?, name(y)?))
}
/// Reading it twice changes nothing: n, 100, c.shape[0], len(xs)
fn still(e: &Expr) -> bool {
    match &e.kind {
        EK::Name(_) | EK::Int(_) => true,
        EK::Attr(x, n) => n == "shape" && still(x),
        EK::Index(x, i) => still(x) && matches!(i.kind, EK::Int(_)),
        EK::Call(f, a) => name(f).is_some_and(|n| plain_name(n) == "len") && a.len() == 1 && a[0].name.is_none() && !a[0].star && still(&a[0].value),
        _ => false,
    }
}
fn uses(e: &Expr, names: &[&str]) -> bool {
    names.iter().any(|n| syntax::uses_name(e, n))
}
fn find<'a>(target: &'a Expr, iter: &'a Expr, body: &'a [Stmt]) -> Option<Product<'a>> {
    let (i, n) = (name(target)?, upto(iter)?);
    let [Stmt { kind: SK::For { target, iter, body, orelse, .. }, .. }] = body else { return None };
    let (j, m) = (name(target)?, upto(iter)?);
    let [Stmt { kind: SK::Assign(first, zero), .. }, Stmt { kind: SK::For { target, iter, body, orelse: other, .. }, .. }, Stmt { kind: SK::Assign(out, sum), .. }] = &body[..] else { return None };
    let (k, inner) = (name(target)?, upto(iter)?);
    if !orelse.is_empty() || !other.is_empty() {
        return None;
    }
    let ([s], [out]) = (&first[..], &out[..]) else { return None };
    let s = name(s)?;
    let nothing = |e: &Expr| matches!(e.kind, EK::Int(0)) || matches!(e.kind, EK::Float(v) if v.to_bits() == 0);
    let begins = match &zero.kind {
        EK::Call(f, a) => name(f).is_some_and(|n| plain_name(n) == "f32") && a.len() == 1 && nothing(&a[0].value),
        EK::Float(_) => nothing(zero),
        _ => false,
    };
    let [Stmt { kind: SK::AugAssign(t, BinOp::Add, v), .. }] = &body[..] else { return None };
    let EK::Bin(BinOp::Mul, x, y) = &v.kind else { return None };
    if !begins || name(t) != Some(s) || name(sum) != Some(s) {
        return None;
    }
    let (c, ci, cj) = place(out)?;
    let (mut p, mut q) = (place(x)?, place(y)?);
    if (p.1, p.2) != (i, k) {
        std::mem::swap(&mut p, &mut q);
    }
    let names = [i, j, k, s];
    let apart = (0..4).all(|x| (0..x).all(|y| names[x] != names[y]));
    if !apart || (p.1, p.2) != (i, k) || (q.1, q.2) != (k, j) || (ci, cj) != (i, j) {
        return None;
    }
    if [n, m, inner].iter().any(|e| !still(e) || uses(e, &names)) || [p.0, q.0, c].iter().any(|e| uses(e, &names)) {
        return None;
    }
    Some(Product { arrays: [p.0, q.0, c], sizes: [n, m, inner] })
}

impl Checker {
    /// gpu._product(a, b, c, n, m, inner), when the loop is a product of matrices of f32
    pub fn product_of(&mut self, fx: &mut Fx, target: &Expr, iter: &Expr, body: &[Stmt], sp: Span) -> Res<Option<TE>> {
        let Some(p) = find(target, iter, body) else { return Ok(None) };
        // a program may have a range(), f32() or len() of its own
        if ["range", "f32", "len"].iter().any(|n| fx.names.contains_key(*n) || self.modules[fx.module].names.contains_key(*n)) {
            return Ok(None);
        }
        let Some(gpu) = self.modules.iter().position(|m| m.is_std && m.name == "gpu") else { return Ok(None) };
        let mut args = vec![];
        for a in p.arrays {
            let v = self.value(fx, a, None)?;
            let fits = match self.adt(v.ty) {
                Some((c, t)) if self.class_def(c).name == "ndarray" && t.len() == 2 && self.t.sh(t[0]) == F32 => {
                    matches!(self.t.k(self.t.sh(t[1])), TyK::Tuple(s) if s.len() == 2) && self.modules[gpu].names.get("ndarray").is_some_and(|s| matches!(s, Sym::Class(k) if *k == c))
                }
                _ => false,
            };
            if !fits {
                return Ok(None);
            }
            args.push(v);
        }
        for n in p.sizes {
            let v = self.value(fx, n, Some(INT))?;
            if !self.t.is_int(v.ty) && !self.t.is_int_lit(v.ty) {
                return Ok(None);
            }
            args.push(self.coerce(fx, v, INT, "a size")?);
        }
        let Some(Sym::Func(f)) = self.modules[gpu].names.get("_product").cloned() else { return Ok(None) };
        Ok(Some(self.call_def(fx, &f, gpu as ModId, None, calls::te_args(args), None, sp)?))
    }
}
