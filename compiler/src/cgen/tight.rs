//! Small containers that stand in the program text, or that are bound to one name and never change: `c in b"+-*/"`, `x in [1, 2, 3]`,
//! `s[i] in "aeiou"`, `b"+-*/"[i]`. Evaluating them made a new list or set each time, only to look into it once. Here they become comparisons, bit
//! masks and static tables.
use super::exprs::{const_val, te};
use super::*;
use crate::ast::CmpOp;

/// More texts than this go into a table where each has its own place.
const MOST_COMPARED: usize = 3;
/// More values than this are not compared one by one.
const MAX_TESTS: usize = 16;
/// Bits of a table that says which numbers are in the container
const MAX_BITS: i128 = 1 << 12;

impl Gen<'_> {
    /// The elements of a container, when nobody can tell whether it was made: looking at them raises nothing and changes nothing.
    pub fn elements(&mut self, c: &TE) -> Option<Vec<TE>> {
        let v = match &c.k {
            TX::Bytes(b) => b.iter().map(|x| te(TX::Int(*x as i128), U8, c.sp)).collect(),
            TX::List(v) | TX::Set(v) => v.clone(),
            _ if self.fixed_set(c).is_some() => self.fixed_set(c).unwrap().to_vec(),
            _ if self.harmless(c) => self.constant_items(c)?.to_vec(),
            _ => return None,
        };
        v.iter().all(|x| self.harmless(x)).then_some(v)
    }

    /// Sets of texts that a variable gets in one place, from the program text, and that the whole program only looks into: `KEYWORDS = {"if", ...}` with
    /// `word in KEYWORDS`. Any other use of the variable counts as a change.
    pub fn find_fixed_sets(&mut self) {
        if self.c.uses_python {
            return;
        }
        #[derive(Default)]
        struct Use {
            all: u32,
            looks: u32,
            texts: Vec<Vec<TE>>,
        }
        let uses = std::cell::RefCell::new(HashMap::<Fixed, Use>::new());
        for (i, x) in self.c.insts.iter().enumerate() {
            let i = i as InstId;
            let look = |e: &TE| if let Some(v) = fixed_key(i, e) { uses.borrow_mut().entry(v).or_default().looks += 1; };
            let other = |v: Fixed| uses.borrow_mut().entry(v).or_default().all += 1;
            x.body.params.iter().for_each(|l| other((Some(i), *l)));
            stmts::deep(
                &x.body.stmts,
                &mut |e| match &e.k {
                    TX::Global { id, .. } if matches!(self.k(e.ty), TyK::Set(_)) => other((None, *id)),
                    TX::Local(l) if matches!(self.k(e.ty), TyK::Set(_)) => other((Some(i), *l)),
                    TX::Op("in.set", v) => look(&v[1]),
                    TX::Op("len", v) => look(&v[0]),
                    TX::WalrusGlobal(g, _) => other((None, *g)),
                    TX::Walrus(l, _) => other((Some(i), *l)),
                    _ => {}
                },
                &mut |s| match &s.k {
                    SX::Set(p, TE { k: TX::Set(v), .. }) if v.iter().all(|x| matches!(x.k, TX::Str(_))) => if let Some(g) = fixed_key(i, p) {
                        look(p);
                        uses.borrow_mut().entry(g).or_default().texts.push(v.clone());
                    },
                    SX::For(srcs, ..) => {
                        srcs.iter().filter(|s| s.kind == Src::Set).for_each(|s| look(&s.e[0]));
                        srcs.iter().flat_map(|s| &s.vars).for_each(|l| other((Some(i), *l)));
                    }
                    _ => {}
                },
            );
        }
        self.fixed_sets = uses.into_inner().into_iter().filter(|(_, u)| u.all == u.looks && u.texts.len() == 1).map(|(g, mut u)| (g, u.texts.remove(0))).collect();
    }
    pub fn fixed_set(&self, e: &TE) -> Option<&Vec<TE>> {
        if matches!(e.k, TX::Global { checked: true, .. }) {
            return None; // it may have no value yet
        }
        self.fixed_sets.get(&fixed_key(self.f.inst, e)?)
    }

    /// `x in c` for such a container
    pub fn in_literal(&mut self, x: &TE, c: &TE) -> Option<String> {
        if self.c.t.sh(c.ty) == STR {
            return if let TX::Str(s) = &c.k { self.in_text(x, s) } else { None };
        }
        let (TyK::List(t) | TyK::Set(t)) = self.k(c.ty) else { return None };
        let scalar = matches!(self.k(t), TyK::Int(_) | TyK::Bool | TyK::F64 | TyK::F32 | TyK::Str) || self.plain_enum(t);
        if !scalar && (!matches!(self.k(t), TyK::Tuple(_)) || self.user_code(t)) {
            return None;
        }
        let v = self.elements(c)?;
        let (value, ct) = (self.ex(x), self.cty(t));
        let (pre, x) = if matches!(x.k, TX::Local(_)) && self.eff(x) == 0 { (String::new(), value) } else {
            let n = self.tmp();
            (format!("{ct} {n} = {value}; "), n)
        };
        let numbers: Option<Vec<i128>> = if matches!(self.k(t), TyK::Int(_)) { v.iter().map(const_val).collect() } else { None };
        let test = match numbers {
            _ if v.is_empty() => "false".to_string(),
            Some(n) => self.among(&x, t, n),
            None if v.len() > MOST_COMPARED && self.text_table(&v).is_some() => {
                let (name, m, shift) = self.text_table(&v).expect("a table");
                format!("bg_in_table({x}, {name}, {m:#x}ull, {shift})")
            }
            None if v.len() > MAX_TESTS => return None,
            None => {
                let one = |g: &mut Self, y: &TE| match &y.k {
                    TX::Str(s) => g.eq_lit(&x, s),
                    _ => {
                        let y = g.ex(y);
                        g.eq_text(t, &x, &y)
                    }
                };
                v.iter().map(|y| one(self, y)).collect::<Vec<_>>().join(" || ")
            }
        };
        Some(if pre.is_empty() { format!("({test})") } else { format!("({{ {pre}(bool)({test}); }})") })
    }

    /// Texts of at most 15 bytes in a table where each has a place of its own: one look tells whether a text is among them. The texts are values of
    /// two words, and a longer text is never equal to one of these. Returns the name, the factor and the shift of the place.
    fn text_table(&mut self, v: &[TE]) -> Option<(String, u64, u32)> {
        if switches::off("tables") {
            return None;
        }
        let mut words: Vec<(u64, u64)> = v.iter().map(|x| if let TX::Str(s) = &x.k { (s.len() < 16).then(|| super::text::words(s)) } else { None }).collect::<Option<_>>()?;
        words.sort();
        words.dedup();
        let mut m = 0x9e37_79b9_7f4a_7c15u64;
        for bits in usize::BITS - (words.len() - 1).leading_zeros()..12 {
            for _ in 0..3000 {
                m = m.wrapping_mul(0xd134_2543_de82_ef95).wrapping_add(0x2545_f491_4f6c_dd1d) | 1;
                let mut table = vec![(0u64, 0u64); 1 << bits];
                let free = words.iter().all(|&(a, b)| {
                    let place = &mut table[((a ^ b.wrapping_mul(0x9fb2_1c65_1e98_df25)).wrapping_mul(m) >> (64 - bits)) as usize];
                    std::mem::replace(place, (a, b)) == (0, 0)
                });
                if free {
                    let items: Vec<String> = table.iter().map(|(a, b)| format!("{{ {a:#x}ull, {b:#x}ull }}")).collect();
                    return Some((self.constant_data("const BgTwo", &items.join(", ")), m, 64 - bits));
                }
            }
        }
        None
    }

    /// Is the number `x` of type `t` one of `v`?
    fn among(&mut self, x: &str, t: Ty, mut v: Vec<i128>) -> String {
        v.sort();
        v.dedup();
        let (lo, hi) = (v[0], v[v.len() - 1]);
        // the distance from the smallest one, in 64 bits that wrap around: also right for numbers below it and for negative ones
        let from = |k: i128| if k == 0 { format!("(u64){x}") } else { format!("((u64){x} - {}ull)", k as u64) };
        if v.len() > 2 && hi - lo == v.len() as i128 - 1 {
            return format!("{} <= {}ull", from(lo), hi - lo);
        }
        if v.len() > 3 && hi - lo < MAX_BITS {
            let byte = matches!(self.k(t), TyK::Int(IntK::U8));
            let lo = if byte && hi - lo >= 64 { 0 } else { lo };
            let mut words = vec![0u64; if byte && lo == 0 && hi >= 64 { 4 } else { ((hi - lo) / 64 + 1) as usize }];
            v.iter().for_each(|k| words[((k - lo) / 64) as usize] |= 1 << ((k - lo) % 64));
            let k = self.tmp();
            if let [w] = words[..] {
                return format!("({{ const u64 {k} = {}; {k} < 64 && ({w}ull >> {k} & 1); }})", from(lo));
            }
            let text: Vec<String> = words.iter().map(|w| format!("{w}ull")).collect();
            let (name, n) = (self.constant_data("u64 const", &text.join(", ")), words.len());
            let inside = if byte && n == 4 { String::new() } else { format!("{k} < {} && ", n * 64) };
            return format!("({{ const u64 {k} = {}; {inside}({name}[{k} / 64] >> {k} % 64 & 1); }})", from(lo));
        }
        if v.len() <= MAX_TESTS {
            return v.iter().map(|k| format!("{x} == {}", self.int_lit(*k, t))).collect::<Vec<_>>().join(" || ");
        }
        let TyK::Int(kind) = self.k(t) else { unreachable!("numbers") };
        let (y, list) = (self.tmp(), self.c.t.list(t));
        let items: Vec<TE> = v.iter().map(|k| te(TX::Int(*k), t, Span::default())).collect();
        let name = self.constant_array(list, &items);
        self.cty(list); // the search comes with the code for lists
        format!("({{ const {} {y} = {x}; cy_scan_{}({name}, 0, {}, &{y}) >= 0; }})", kind.c_name(), kind.c_name(), v.len())
    }

    /// `x in "+-*/"`: nearly always x is one character
    fn in_text(&mut self, x: &TE, s: &str) -> Option<String> {
        if s.is_empty() || !s.is_ascii() {
            return None;
        }
        let half = |k: u8| s.bytes().filter(|b| b / 64 == k).fold(0u64, |w, b| w | 1 << (b % 64));
        let set = format!("{}ull, {}ull", half(0), half(1));
        if let TX::Index(t, i) = &x.k {
            if self.c.t.sh(t.ty) == STR {
                let loc = self.loc(x.sp);
                let c = self.seq(&[t, i], |_, x| format!("bg_ord_at({}, {}, {loc})", x[0], x[1]));
                return Some(format!("bg_ascii_in({c}, {set})"));
            }
        }
        let x = self.ex(x);
        Some(self.in_lit(&x, s))
    }

    /// `"a" <= c`, `s[i] < "0"`: the order of a text and a text of one ASCII character
    pub fn cmp_char(&mut self, op: CmpOp, a: &TE, b: &TE) -> Option<String> {
        let (x, l, op) = match (&a.k, &b.k) {
            (_, TX::Str(l)) => (a, l, op),
            (TX::Str(l), _) => (b, l, op.flip()),
            _ => return None,
        };
        let c = *l.as_bytes().first().filter(|c| l.len() == 1 && c.is_ascii())?;
        if let TX::Index(t, i) = &x.k {
            if self.c.t.sh(t.ty) == STR {
                let loc = self.loc(x.sp);
                return Some(self.seq(&[t, i], |_, x| format!("(bg_ord_at({}, {}, {loc}) {} {c})", x[0], x[1], op.symbol())));
            }
        }
        let x = self.ex(x);
        Some(match op {
            CmpOp::Lt => format!("bg_text_lt({x}, {c})"),
            CmpOp::Le => format!("bg_text_le({x}, {c})"),
            CmpOp::Gt => format!("(!bg_text_le({x}, {c}))"),
            _ => format!("(!bg_text_lt({x}, {c}))"),
        })
    }

    /// `b"+-*/"[i]` and `[10, 20, 30][i]`: static data. `[a, b, c][i]`: nobody else sees this list, so its elements only pass over the stack.
    pub fn literal_index(&mut self, e: &TE, b: &TE, i: &TE) -> Option<String> {
        if !matches!(&b.k, TX::Bytes(_) | TX::List(_)) {
            return None;
        }
        let Some(v) = self.elements(b).filter(|v| (1..=4096).contains(&v.len()) && v.iter().all(|x| self.is_constant(x))) else {
            return self.passing_list(e, b, i);
        };
        let n = v.len() as i128;
        if let Some(k) = const_val(i).filter(|k| (-n..n).contains(k)) {
            return Some(self.ex(&v[(k + if k < 0 { n } else { 0 }) as usize]));
        }
        let name = self.constant_array(b.ty, &v);
        let (ix, loc) = (self.ex(i), self.loc(e.sp));
        Some(match self.index_check(e, i) {
            "" => format!("{name}[{ix}]"), // ranges.rs knows that it is inside
            f => format!("{name}[{f}({ix}, {n}LL, {loc})]"),
        })
    }
    fn passing_list(&mut self, e: &TE, b: &TE, i: &TE) -> Option<String> {
        let (TX::List(v), TyK::List(t)) = (&b.k, self.k(b.ty)) else { return None };
        if !(1..=MAX_TESTS).contains(&v.len()) || matches!(self.k(t), TyK::Unit | TyK::Never) || self.sites.check {
            return None;
        }
        let (ct, a) = (self.cty(t), format!("a{}", self.id()));
        let mut o = format!("({{ {ct} {a}[{}]; ", v.len());
        for (k, x) in v.iter().enumerate() {
            let x = self.ex(x);
            o += &format!("{a}[{k}] = {x}; ");
        }
        let (ix, loc) = (self.ex(i), self.loc(e.sp));
        Some(match self.index_check(e, i) {
            "" => format!("{o}{a}[{ix}]; }})"),
            f => format!("{o}{a}[{f}({ix}, {}LL, {loc})]; }})", v.len()),
        })
    }
}

/// A variable of a function, or (None) a global one
pub type Fixed = (Option<InstId>, u32);
fn fixed_key(i: InstId, e: &TE) -> Option<Fixed> {
    match e.k {
        TX::Global { id, .. } => Some((None, id)),
        TX::Local(l) => Some((Some(i), l)),
        _ => None,
    }
}
