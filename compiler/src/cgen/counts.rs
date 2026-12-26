//! Counting needs no test for overflow: in `n = 0`, followed by `for x in xs: if x.alive: n += 1`, there are fewer rounds than a list can have
//! elements, so n stays far below the limit of an int. Without the test the C compiler adds the condition instead of jumping over the addition,
//! and it may use vectors.
//!
//! For every addition of a small constant the last `n = constant` in front of it, in the same block or in one around it, starts the count anew: the
//! addition runs at most as often as the loops between the two have rounds together. A variable that something else sets as well stays as it is.
use super::stmts::deep;
use super::*;
use crate::ast::BinOp;

/// No list and no text has more than 2**ELEMENTS elements.
const ELEMENTS: u32 = 47;
/// Steps and first values of a count have at most this many bits.
const STEP: u32 = 16;
/// The largest count, far enough from 63 bits for the sums that it is a part of
const MOST: u32 = 60;

#[derive(Clone, Copy, Default)]
struct Count {
    /// Statements that set the variable and are understood
    seen: u32,
    /// An addition that may run any number of times
    bad: bool,
    /// Is something subtracted, or a negative number the first one?
    below: bool,
    /// All additions together, and the largest first value
    most: u128,
}

struct Walk {
    found: HashMap<LocalId, Count>,
    /// Rounds of the loops around this place, as a power of two; None: any number
    loops: Vec<Option<u32>>,
    /// Counts that start in the blocks around this place, and the number of loops around the start
    starts: Vec<(LocalId, usize)>,
}

/// The smallest power of two above a constant with few bits
fn small(e: &TE) -> Option<(u32, bool)> {
    match &e.k {
        TX::Int(v) if v.unsigned_abs() < 1 << STEP => Some((128 - v.unsigned_abs().leading_zeros(), *v < 0)),
        TX::Num(x) if x.ty == BOOL => Some((1, false)),
        _ => None,
    }
}
/// `n += step` or `n = n + step`; the step, and is it subtracted?
fn addition(s: &TS) -> Option<(LocalId, &TE, bool)> {
    let (p, op, x) = match &s.k {
        SX::Aug(p, op, x) => (p, op, x),
        SX::Set(p, TE { k: TX::Bin(op, a, x), .. }) if matches!((&p.k, &a.k), (TX::Local(l), TX::Local(m)) if l == m) => (p, op, &**x),
        _ => return None,
    };
    let TX::Local(l) = p.k else { return None };
    (p.ty == INT && matches!(op, BinOp::Add | BinOp::Sub)).then_some((l, x, *op == BinOp::Sub))
}
/// At most 2**n rounds
fn rounds(src: &[LoopSrc]) -> Option<u32> {
    let of_const = |e: &TE| match &e.k {
        TX::Int(v) => Some(128 - v.unsigned_abs().leading_zeros()),
        TX::Op("len", _) => Some(ELEMENTS),
        _ => None,
    };
    src.iter()
        .filter_map(|s| match (s.kind, &s.e[..]) {
            (Src::List | Src::RevList, [TE { k: TX::List(v), .. }, ..]) => Some(usize::BITS - v.len().leading_zeros()),
            (Src::List | Src::RevList | Src::Str, _) => Some(ELEMENTS),
            (Src::Range | Src::RevRange, [lo, hi, ..]) => Some(of_const(lo)?.max(of_const(hi)?) + 1).filter(|n| *n <= ELEMENTS + 1),
            _ => None,
        })
        .min()
}

impl Walk {
    fn block(&mut self, b: &[TS]) {
        let open = self.starts.len();
        for s in b {
            if let Some((l, x, minus)) = addition(s) {
                let c = self.found.entry(l).or_default();
                c.seen += 1;
                let times = self.starts.iter().rev().find(|x| x.0 == l).and_then(|x| self.loops[x.1..].iter().copied().sum::<Option<u32>>());
                match (small(x), times) {
                    (Some((bits, negative)), Some(n)) if n + bits <= MOST => {
                        c.most += 1u128 << (n + bits);
                        c.below |= negative || minus;
                    }
                    _ => c.bad = true,
                }
                continue;
            }
            match &s.k {
                SX::Set(TE { k: TX::Local(l), ty, .. }, x) if *ty == INT => {
                    if let (TX::Int(_), Some((bits, negative))) = (&x.k, small(x)) {
                        let c = self.found.entry(*l).or_default();
                        c.seen += 1;
                        c.below |= negative;
                        c.most = c.most.max(1u128 << bits);
                        self.starts.push((*l, self.loops.len()));
                    }
                }
                SX::If(_, x, y) => {
                    self.block(x);
                    self.block(y);
                }
                SX::Block(x) => self.block(x),
                SX::While(_, x, y) => {
                    self.round(None, x);
                    self.block(y);
                }
                SX::For(src, x, y) => {
                    self.round(rounds(src), x);
                    self.block(y);
                }
                _ => {} // what is in there counts as unknown, see `counts`
            }
        }
        self.starts.truncate(open);
    }
    fn round(&mut self, rounds: Option<u32>, b: &[TS]) {
        self.loops.push(rounds);
        self.block(b);
        self.loops.pop();
    }
}

/// Variables that only count, with the bits that they need, and are they never negative? `writes`: how often each variable is set anywhere.
pub fn counts(b: &[TS], writes: &[u32]) -> Vec<(LocalId, u32, bool)> {
    let mut w = Walk { found: HashMap::new(), loops: vec![], starts: vec![] };
    w.block(b);
    // threads add up their own parts
    let mut shared = HashSet::new();
    deep(b, &mut |_| {}, &mut |s| {
        if let SX::ParFor { reductions, .. } = &s.k {
            shared.extend(reductions.iter().map(|r| r.0));
        }
    });
    let mut out: Vec<_> = w.found.iter().filter(|(l, c)| !c.bad && c.seen == writes[**l as usize] && c.most < 1 << MOST && !shared.contains(*l)).map(|(l, c)| (*l, 129 - c.most.leading_zeros(), !c.below)).collect();
    out.sort();
    out
}
