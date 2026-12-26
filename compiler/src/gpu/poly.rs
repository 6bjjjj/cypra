//! Whole numbers as sums of products of names (`y * w + x - 1`), and a small prover: is such a sum never negative? What depends only on numbers that
//! the loop does not change is left as a condition, which the processor tests before it starts the loop.
use super::kir::Reg;
use std::collections::BTreeMap;
use std::rc::Rc;

#[derive(Clone, PartialEq, Eq, PartialOrd, Ord, Debug, Hash)]
pub enum Sym {
    /// A number from outside of the loop, the length of a list
    Word(usize),
    Len(usize),
    /// Floor division of two sums without variables; the divisor is at least 1 wherever this is used
    Quot(Rc<Poly>, Rc<Poly>),
    /// A variable that is assigned once
    Reg(Reg),
    /// Floor division with variables in it
    Div(Rc<Poly>, Rc<Poly>),
    Min(Rc<Poly>, Rc<Poly>),
    Max(Rc<Poly>, Rc<Poly>),
    /// One of the two
    Pick(Rc<Poly>, Rc<Poly>),
    /// The same thing in another iteration
    Twin(Rc<Sym>),
}
impl Sym {
    /// Does it change from iteration to iteration?
    pub fn varies(&self) -> bool {
        !matches!(self, Sym::Word(_) | Sym::Len(_) | Sym::Quot(..))
    }
    fn weight(&self) -> (u32, usize) {
        match self {
            Sym::Twin(s) => s.weight(),
            Sym::Reg(r) => (0, *r),
            Sym::Div(..) => (1, 0),
            _ => (2, 0),
        }
    }
}

#[derive(Clone, PartialEq, Eq, PartialOrd, Ord, Debug, Hash, Default)]
pub struct Poly(pub BTreeMap<Vec<Sym>, i128>);

impl Poly {
    pub fn num(v: i128) -> Poly {
        let mut p = Poly::default();
        p.add_term(vec![], v);
        p
    }
    pub fn sym(s: Sym) -> Poly {
        let mut p = Poly::default();
        p.add_term(vec![s], 1);
        p
    }
    fn add_term(&mut self, m: Vec<Sym>, c: i128) {
        let x = self.0.entry(m.clone()).or_insert(0);
        *x = x.saturating_add(c);
        if *x == 0 {
            self.0.remove(&m);
        }
    }
    pub fn plus(&self, o: &Poly, f: i128) -> Poly {
        let mut p = self.clone();
        for (m, c) in &o.0 {
            p.add_term(m.clone(), c.saturating_mul(f));
        }
        p
    }
    pub fn add(&self, v: i128) -> Poly {
        self.plus(&Poly::num(v), 1)
    }
    pub fn neg(&self) -> Poly {
        Poly::default().plus(self, -1)
    }
    pub fn times(&self, o: &Poly) -> Option<Poly> {
        if self.0.len() * o.0.len() > 64 {
            return None;
        }
        let mut p = Poly::default();
        for (m, c) in &self.0 {
            for (n, d) in &o.0 {
                let mut k: Vec<Sym> = m.iter().chain(n).cloned().collect();
                if k.len() > 5 {
                    return None;
                }
                k.sort();
                p.add_term(k, c.checked_mul(*d)?);
            }
        }
        Some(p)
    }
    pub fn as_num(&self) -> Option<i128> {
        match self.0.len() {
            0 => Some(0),
            1 => self.0.get(&vec![]).copied(),
            _ => None,
        }
    }
    pub fn varies(&self) -> bool {
        self.0.keys().flatten().any(|s| s.varies())
    }
    /// coefficient * x + rest, when x does not appear in its own coefficient
    pub fn split(&self, x: &Sym) -> Option<(Poly, Poly)> {
        let (mut c, mut rest) = (Poly::default(), Poly::default());
        for (m, v) in &self.0 {
            match m.iter().filter(|s| *s == x).count() {
                0 => rest.add_term(m.clone(), *v),
                1 => c.add_term(m.iter().filter(|s| *s != x).cloned().collect(), *v),
                _ => return None,
            }
        }
        Some((c, rest))
    }
    pub fn syms(&self) -> Vec<Sym> {
        let mut v: Vec<Sym> = self.0.keys().flatten().cloned().collect();
        v.sort();
        v.dedup();
        v
    }
    /// The same for another iteration
    pub fn twin(&self) -> Poly {
        let mut p = Poly::default();
        for (m, c) in &self.0 {
            let mut m: Vec<Sym> = m.iter().map(|s| if s.varies() { Sym::Twin(Rc::new(s.clone())) } else { s.clone() }).collect();
            m.sort();
            p.add_term(m, *c);
        }
        p
    }
}

impl std::fmt::Display for Sym {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        match self {
            Sym::Word(w) => write!(f, "w{w}"),
            Sym::Len(b) => write!(f, "len{b}"),
            Sym::Reg(r) => write!(f, "r{r}"),
            Sym::Quot(a, b) | Sym::Div(a, b) => write!(f, "({a})//({b})"),
            Sym::Min(a, b) => write!(f, "min({a}, {b})"),
            Sym::Max(a, b) => write!(f, "max({a}, {b})"),
            Sym::Pick(a, b) => write!(f, "one({a}, {b})"),
            Sym::Twin(s) => write!(f, "{s}'"),
        }
    }
}
impl std::fmt::Display for Poly {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        let one = |(m, c): (&Vec<Sym>, &i128)| {
            let names = m.iter().map(|s| s.to_string()).collect::<Vec<_>>().join("*");
            if m.is_empty() { format!("{c:+}") } else if c.abs() == 1 { format!("{}{names}", if *c > 0 { "+" } else { "-" }) } else { format!("{c:+}*{names}") }
        };
        write!(f, "{}", if self.0.is_empty() { "0".into() } else { self.0.iter().map(one).collect::<Vec<_>>().join(" ") })
    }
}
/// For looking at what the compiler does
pub fn show(p: &Proof) -> String {
    p.iter().map(|v| v.iter().map(|x| format!("{x} >= 0")).collect::<Vec<_>>().join(" and ")).collect::<Vec<_>>().join("  or  ")
}

/// `p` is at least 0 if all of `needs` are
#[derive(Clone, PartialEq, Debug)]
pub struct Fact {
    pub p: Poly,
    pub needs: Vec<Poly>,
}
impl Fact {
    pub fn new(p: Poly) -> Fact {
        Fact { p, needs: vec![] }
    }
    pub fn twin(&self) -> Fact {
        Fact { p: self.p.twin(), needs: self.needs.clone() }
    }
}

/// What the processor has to test: one of these lists, of which every sum must be at least 0. An empty list needs no test, no list at all means that
/// there is no proof.
pub type Proof = Vec<Vec<Poly>>;

pub fn proven(p: &Proof) -> bool {
    p.iter().any(|x| x.is_empty())
}

pub struct Prover<'a> {
    /// What is known about a variable everywhere
    pub about: &'a dyn Fn(&Sym) -> Vec<Fact>,
}

impl Prover<'_> {
    /// Is p at least 0 where these facts hold?
    pub fn show(&self, p: &Poly, facts: &[Fact]) -> Proof {
        let mut budget = 400;
        let r = self.go(p, facts, 7, &mut budget);
        tidy(r)
    }

    fn go(&self, p: &Poly, facts: &[Fact], depth: u32, budget: &mut u32) -> Proof {
        if let Some(v) = p.as_num() {
            return if v >= 0 { vec![vec![]] } else { vec![] };
        }
        let Some(x) = p.syms().into_iter().filter(|s| s.varies()).max_by_key(|s| s.weight()) else {
            // lengths are never negative; everything else is for the processor to test
            let fine = p.0.iter().all(|(m, c)| *c >= 0 && m.iter().all(|s| matches!(s, Sym::Len(_))));
            return if fine { vec![vec![]] } else { vec![vec![p.clone()]] };
        };
        if depth == 0 || *budget == 0 {
            return vec![];
        }
        *budget -= 1;
        let Some((c, rest)) = p.split(&x) else { return vec![] };
        // the sign of its coefficient; sizes and distances are taken to be positive
        let mut out: Proof = vec![];
        // the same multiple of x stands in a fact: it goes away when the fact is subtracted
        if c.as_num().is_none() {
            for f in facts.iter().cloned().chain((self.about)(&x)) {
                if f.p.split(&x).is_some_and(|(k, _)| k == c) {
                    let r = self.go(&p.plus(&f.p, -1), facts, depth - 1, budget);
                    out.extend(r.into_iter().map(|mut v| { v.extend(f.needs.iter().cloned()); v }));
                }
            }
        }
        for (up, sign) in [(false, c.clone()), (true, c.neg())] {
            // up: the largest value of x counts
            let cond = match sign.as_num() {
                Some(v) if v > 0 => vec![vec![]],
                Some(_) => continue,
                None if !sign.varies() => {
                    // -w * x with an unknown w: only the likely case is tried
                    if sign.0.values().all(|v| *v < 0) { continue }
                    vec![vec![sign.clone()]]
                }
                None => self.go(&sign, facts, depth.min(3) - 1, budget),
            };
            if cond.is_empty() {
                continue;
            }
            let mut tries: Vec<(Poly, Vec<Poly>)> = vec![];
            let mut both = None;
            let inner = if let Sym::Twin(s) = &x { (**s).clone() } else { x.clone() };
            let same = |p: &Rc<Poly>| if matches!(x, Sym::Twin(_)) { p.twin() } else { (**p).clone() };
            match (&inner, up) {
                (Sym::Min(a, b), true) | (Sym::Max(a, b), false) => tries.extend([(same(a), vec![]), (same(b), vec![])]),
                (Sym::Min(a, b) | Sym::Max(a, b) | Sym::Pick(a, b), _) => both = Some((same(a), same(b))),
                _ => {}
            }
            if let Some((a, b)) = both {
                let at = |v: &Poly| c.times(v).map(|t| t.plus(&rest, 1));
                if let (Some(p), Some(q)) = (at(&a), at(&b)) {
                    let one = self.go(&p, facts, depth - 1, budget);
                    let two = if one.is_empty() { vec![] } else { self.go(&q, facts, depth - 1, budget) };
                    out.extend(all(all(one, two), cond.clone()));
                }
            }
            for f in facts.iter().cloned().chain((self.about)(&x)) {
                let Some((k, r)) = f.p.split(&x) else { continue };
                // x + r >= 0 or -x + r >= 0
                match k.as_num() {
                    Some(1) if !up => tries.push((r.neg(), f.needs.clone())),
                    Some(-1) if up => tries.push((r, f.needs.clone())),
                    // 16 * x + r >= 0, and p has 128 * x: eight times the fact goes away. So 8 * (t % 16) <= 120 follows from t % 16 <= 15
                    Some(k) if k.abs() > 1 => {
                        let Some(c) = c.as_num().filter(|c| (*c > 0) == (k > 0) && c % k == 0) else { continue };
                        let r = self.go(&p.plus(&f.p, -(c / k)), facts, depth - 1, budget);
                        out.extend(r.into_iter().map(|mut v| { v.extend(f.needs.iter().cloned()); v }));
                        if out.iter().any(|x| x.is_empty()) {
                            return vec![vec![]];
                        }
                    }
                    _ => {}
                }
            }
            tries.dedup();
            for (bound, needs) in tries {
                let Some(p) = c.times(&bound).map(|t| t.plus(&rest, 1)) else { continue };
                let r = self.go(&p, facts, depth - 1, budget);
                let r = all(r, cond.clone());
                let r = r.into_iter().map(|mut v| { v.extend(needs.iter().cloned()); v });
                out.extend(r);
                if out.iter().any(|x| x.is_empty()) {
                    return vec![vec![]];
                }
            }
        }
        tidy(out)
    }
}

/// Both proofs together
pub fn all(a: Proof, b: Proof) -> Proof {
    let mut out = vec![];
    for x in &a {
        for y in &b {
            out.push(x.iter().chain(y).cloned().collect());
        }
    }
    tidy(out)
}
fn tidy(p: Proof) -> Proof {
    let mut out: Proof = vec![];
    for mut v in p {
        v.sort();
        v.dedup();
        v.retain(|x| x.as_num().is_none_or(|n| n < 0));
        if v.iter().any(|x| x.as_num().is_some_and(|n| n < 0)) || out.contains(&v) {
            continue;
        }
        out.push(v);
    }
    out.sort_by_key(|v| v.len());
    // the easiest ones are enough
    out.truncate(4);
    if out.first().is_some_and(|v| v.is_empty()) { vec![vec![]] } else { out }
}
