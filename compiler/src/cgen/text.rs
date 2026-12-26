//! Texts are values of 16 bytes (runtime/text.h): constants, None, and operations that need no call.
use super::*;

/// Ends the path of a text in the lists of references, see `ptr_paths`.
pub const MARK: &str = "'";

/// The two words of a text: of a long one the first is the address of its bytes.
pub fn words(s: &str) -> (u64, u64) {
    let b = s.as_bytes();
    if b.len() > 15 {
        let more = b.iter().filter(|c| **c & 0xC0 == 0x80).count().min((1 << 25) - 1);
        return (0, b.len() as u64 | (more as u64) << 36 | 1 << 61);
    }
    let word = |b: &[u8]| b.iter().rev().fold(0, |w, c| w << 8 | *c as u64);
    (word(&b[..b.len().min(8)]), word(&b[b.len().min(8)..]) | (0x80 | b.len() as u64) << 56)
}

impl Gen<'_> {
    /// Texts, also those that may be None
    pub fn is_text(&self, t: Ty) -> bool {
        match self.c.t.k(t) {
            TyK::Str => true,
            TyK::Opt(x) => self.is_text(*x),
            _ => false,
        }
    }
    /// C type of what functions return for type `t`: a text as CyR, see runtime/text.h
    pub fn ret_type(&mut self, t: Ty) -> String {
        if self.is_text(t) { "CyR".into() } else { self.cty(t) }
    }
    /// The value of the call `call` of a function that returns type `t`
    pub fn from_ret(&self, t: Ty, call: String) -> String {
        if self.is_text(t) { format!("cy_s({call})") } else { call }
    }
    /// What `return` gets for the value `v`
    pub fn to_ret(&self, t: Ty, v: &str) -> String {
        if self.is_text(t) { format!("cy_r({v})") } else { v.to_string() }
    }
    /// A constant. `canonical` in stmts.rs knows this form.
    pub fn str_lit(&mut self, s: &str) -> String {
        let (a, b) = words(s);
        if s.len() <= 15 {
            return format!("CY_SS({a:#x}ull, {b:#x}ull)");
        }
        let i = match self.strs.get(s) {
            Some(i) => *i,
            None => {
                let i = self.strs.len();
                self.strs.insert(s.to_string(), i);
                // like an object of the heap: the header keeps the hash
                writeln!(self.data, "static char S{i}[] __attribute__((aligned(8))) = BG_TEXT_HEAD {};", c_str(s)).unwrap();
                i
            }
        };
        format!("CY_SL(S{i} + 8, {b:#x}ull)")
    }

    /// `x == a constant`; x is used once
    pub fn eq_lit(&mut self, x: &str, lit: &str) -> String {
        if lit.len() > 15 {
            return format!("bg_str_eq_lit({x}, {}, {})", c_str(lit), lit.len());
        }
        let (a, b) = words(lit);
        format!("bg_str_is({x}, {a:#x}ull, {b:#x}ull)")
    }

    /// `x.startswith("a constant")`
    pub fn starts_lit(&mut self, x: &str, lit: &str) -> Option<String> {
        if lit.is_empty() || lit.len() > 15 || lit.contains('\0') {
            return None;
        }
        let ((a, b), n) = (words(lit), lit.len() as u32);
        let mask = |n: u32| if n >= 8 { !0u64 } else { (1u64 << (8 * n)) - 1 };
        let (m, k) = (mask(n), mask(n.saturating_sub(8)));
        Some(format!("bg_str_starts({x}, {a:#x}ull, {:#x}ull, {m:#x}ull, {k:#x}ull)", b & k))
    }

    /// For the keys of dictionaries and sets, see textkey.h. A dictionary does not use the lowest bits of a hash, and replaces it when it is 0.
    /// K_LONG: the same hash for a long text, mostly without a call.
    pub fn key_hash(&mut self, k: Ty) -> String {
        let long = if self.c.t.sh(k) == STR { "\n#define K_LONG(k) (cy_long_hash(k) | 1)" } else { "" };
        if self.is_text(k) { format!("({} | 1)\n#define K_QUICK(a, b) bg_same_text(a, b){long}", self.hash_text(k, "k")) } else { self.hash_text(k, "k") }
    }

    /// The only character of a constant when it is ASCII and not 0, which the functions bg_str_* for one character ask for
    pub fn one_char(&self, e: &TE) -> Option<u8> {
        match &e.k {
            TX::Str(l) if l.len() == 1 && l.as_bytes()[0] != 0 => Some(l.as_bytes()[0]),
            TX::Some(x) => self.one_char(x),
            _ => None,
        }
    }

    /// Calls with constants, and `strip`, that can do without a function most of the time
    pub fn quick_call(&mut self, n: &str, v: &[TE]) -> Option<String> {
        let one = v.get(1).and_then(|x| self.one_char(x));
        match (n, one) {
            ("str.replace", Some(c)) => Some(self.seq(&[&v[0], &v[2], &v[3]], |_, x| format!("bg_str_replace({}, {c}, {}, {})", x[0], x[1], x[2]))),
            ("str.strip" | "str.lstrip" | "str.rstrip", _) => {
                let sides = match n { "str.strip" => 3, "str.lstrip" => 1, _ => 2 };
                Some(match (one, &v[1].k) {
                    (Some(c), _) => format!("bg_str_strip_one({}, {c}, {sides})", self.ex(&v[0])),
                    (_, TX::None) => {
                        let x = self.ex(&v[0]);
                        match one_call(&x, "bg_str_slice(") {
                            Some(args) => format!("bg_str_strip_part({sides}, {args})"), // text[a:b].strip(): nobody else sees the slice
                            None => format!("bg_str_strip({x}, {sides})"),
                        }
                    }
                    _ => self.seq_all(v, |_, x| format!("cy_str_strip({}, {}, {sides})", x[0], x[1])),
                })
            }
            ("str.endswith", _) => match &v[1].k {
                TX::Str(l) if (1..=15).contains(&l.len()) => {
                    let ((a, b), n) = (words(l), l.len());
                    let x = self.ex(&v[0]);
                    Some(format!("bg_str_ends({x}, {a:#x}ull, {:#x}ull, {n})", b & (!0 >> 8)))
                }
                _ => None,
            },
            _ => None,
        }
    }

    /// `p = p + a + b`: the same as p += a, p += b, which lets a long text grow in place. The value of `v` is then this expression.
    pub fn appended(&mut self, p: &TE, v: &TE) -> Option<String> {
        fn same(a: &TE, b: &TE) -> bool {
            match (&a.k, &b.k) {
                (TX::Local(x), TX::Local(y)) => x == y,
                (TX::Global { id: x, checked: false }, TX::Global { id: y, checked: false }) => x == y,
                (TX::Field(x, i, _), TX::Field(y, j, _)) => i == j && matches!((&x.k, &y.k), (TX::Local(a), TX::Local(b)) if a == b),
                _ => false,
            }
        }
        let mut rest = vec![];
        let mut e = v;
        while let (TX::Bin(crate::ast::BinOp::Add, l, r), false) = (&e.k, self.is_ready(e)) {
            if self.eff(r) > 1 {
                return None; // it may change p, whose value was read before
            }
            rest.push(&**r);
            e = l;
        }
        if rest.is_empty() || self.c.t.sh(v.ty) != STR || self.eff(e) > 1 || !same(e, p) {
            return None;
        }
        rest.reverse();
        if let Some(t) = self.grown(e, &rest) {
            return Some(t);
        }
        rest.insert(0, e);
        Some(self.seq(&rest, |_, x| x[1..].iter().fold(x[0].clone(), |s, r| match one_call(r, "cy_str_at(") {
            Some(args) => format!("bg_str_append_at({s}, {args})"),
            None => match one_call(r, "bg_str_slice(") {
                Some(args) => format!("bg_str_append_part({s}, {args})"),
                None => format!("bg_str_append({s}, {r})"),
            },
        })))
    }

    /// `x in "a constant of ASCII characters"` where x is one character, most of the time: the set of them is two words of bits.
    pub fn in_lit(&mut self, x: &str, lit: &str) -> String {
        let mut set = [0u64; 2];
        for c in lit.bytes() {
            set[c as usize >> 6] |= 1 << (c & 63);
        }
        let whole = self.str_lit(lit);
        format!("bg_str_in({x}, {:#x}ull, {:#x}ull, {whole})", set[0], set[1])
    }
}

/// The arguments of `x` when it is nothing but one call that begins with `name`, which includes the bracket.
fn one_call<'a>(x: &'a str, name: &str) -> Option<&'a str> {
    let args = x.strip_prefix(name)?.strip_suffix(')')?;
    let mut depth = 0;
    for c in args.chars() {
        match c {
            '(' => depth += 1,
            ')' => depth -= 1,
            '"' | '\'' => return None,
            _ => {}
        }
        if depth < 0 {
            return None;
        }
    }
    (depth == 0).then_some(args)
}
