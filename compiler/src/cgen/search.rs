//! Loops that look for the first byte that ends them: `while d[i] >= 32 and d[i] != 34: i += 1`, `while i < n and s[i] in " \t": i += 1`. The C
//! compiler cannot put a loop into vectors whose end is not known in front of it. So a block goes in front of the loop that looks at 16 bytes at
//! a time and moves the counter on to the first place where the loop may end. The loop itself stays as it is and goes on from there: it does
//! everything that has an effect or raises, and it finds the end when fewer than 16 bytes are left.
//!
//! What makes that right: the rounds that are left out change nothing but the counter and variables that every round sets anew. All bytes that
//! the block reads exist, because it stays below the length of every list and text in the condition. Whether a round would have looked at all of
//! them does not matter, looking has no effect. A condition with anything else in it gets no block.
use super::exprs::{const_val, te};
use super::*;
use crate::ast::{BinOp, CmpOp};

/// A byte that the condition looks at may be this far behind the counter.
const FAR: i128 = 8;
/// With more ranges than this a set of bytes is not worth it.
const RANGES: usize = 6;

/// Something in the place of the counter that has a byte in every lane of a vector
#[derive(Clone)]
struct Lane {
    /// C variable with the vector
    x: String,
    /// A character of a text, not a number
    char: bool,
}
/// A test for all lanes at once: a C vector with 255 where it is true and 0 where it is not, and the bytes for which it is true, a bit for each.
/// Where that depends on values of the running program it is a guess, which only decides how the search begins.
#[derive(Clone)]
struct Test {
    x: String,
    set: [u64; 4],
}
impl Test {
    fn both(self, o: Test, and: bool) -> Test {
        let set = std::array::from_fn(|i| if and { self.set[i] & o.set[i] } else { self.set[i] | o.set[i] });
        Test { x: format!("({} {} {})", self.x, if and { "&" } else { "|" }, o.x), set }
    }
    fn not(self) -> Test {
        Test { x: self.x.strip_prefix('~').map_or_else(|| format!("~{}", self.x), |x| x.to_string()), set: self.set.map(|w| !w) }
    }
}

#[derive(Default)]
struct Find {
    id: u32,
    /// The counter
    at: Option<TE>,
    /// Lists and texts by their C code: number of the variables d and n, and how far behind the counter the loop looks at most
    lists: Vec<(String, i128)>,
    /// Variables that stand for a byte, and those that stand for the result of a test
    names: HashMap<LocalId, Lane>,
    tests: HashMap<LocalId, Test>,
    /// Variables that the loop sets
    set: HashSet<LocalId>,
    /// Are there variables that somebody may read after the loop?
    seen: bool,
    loads: Vec<(usize, i128)>,
    /// C code in front of the block, and what the counter stays below
    pre: String,
    limits: Vec<String>,
}

impl Gen<'_> {
    /// Writes the block for `while c: b`, if it is such a loop. The result is a label for the end of the loop when the block may have found it.
    pub fn search_while(&mut self, o: &mut String, c: &TE, b: &[TS], has_else: bool) -> Option<String> {
        if !self.may_search() {
            return None;
        }
        let (TS { k: last, .. }, rest) = b.split_last()?;
        let at = match last {
            SX::Aug(p, BinOp::Add, x) if const_val(x) == Some(1) => p,
            SX::Set(p, TE { k: TX::Bin(BinOp::Add, a, x), .. }) if const_val(x) == Some(1) && same_place(p, a) => p,
            _ => return None,
        };
        if self.c.t.sh(at.ty) != INT || !self.is_counter(at) {
            return None;
        }
        let mut f = Find { id: self.id(), at: Some(at.clone()), ..Find::default() };
        f.note_sets(rest);
        stmts::each_expr(c, &mut |e| if let TX::Walrus(l, _) = e.k { f.set.insert(l); });
        let mut stops: Vec<Test> = vec![];
        let ok = self.search_cond(&mut f, c, &mut stops).is_some() && rest.iter().all(|s| self.search_stmt(&mut f, s, &mut stops).is_some());
        if !ok || stops.is_empty() || f.lists.is_empty() {
            return None;
        }
        let p = self.place(at);
        // `while c: i += 1` and nothing else: where the block stops, the loop is over
        let end = (rest.is_empty() && !has_else && !f.seen).then(|| format!("E{}", f.id));
        // Of blanks or digits there are few in a row, often none: single tests first. Of what most bytes are, such as all but a quote, there are many.
        let many = stops.iter().fold([0; 4], |s, t: &Test| std::array::from_fn(|i| s[i] | t.set[i])).iter().map(|w| w.count_zeros()).sum::<u32>() > 128;
        if let Some(e) = end.as_ref().filter(|_| !many) {
            let c = self.ex(c);
            writeln!(o, "if (!({c})) goto {e};\n{p} += 1;\nif (!({c})) goto {e};").unwrap();
        }
        self.write_search(o, &f, &stops, &[p], !matches!(c.k, TX::Bool(true)), end.as_deref());
        end
    }
    /// The same for `for i in range(a, n): if ...: break`, `for c in d: ...`, `for i, c in enumerate(d): ...`, and so for `any(...)` and `all(...)`.
    /// `conds`, `pre` and `steps` are the parts of the C loop that follows. At least one round is left for it, which sets the variables.
    pub fn search_for(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], pre: &str, steps: &[String], b: &[TS]) {
        if !self.may_search() || self.f.gen || srcs.len() > 2 || b.is_empty() {
            return;
        }
        let small = b.iter().all(|s| match &s.k {
            SX::Set(TE { k: TX::Local(_), .. }, _) => true,
            SX::If(_, a, b) => b.is_empty() && leaves(a),
            _ => false,
        });
        if !small {
            return;
        }
        let mut f = Find { id: self.id(), ..Find::default() };
        f.note_sets(b);
        let (mut counters, mut steps, mut conds) = (vec![], steps.iter(), conds.iter());
        for s in srcs {
            let v = s.vars.first().copied().filter(|v| *v != u32::MAX);
            if let Some(v) = v {
                f.set.insert(v);
            }
            if s.kind != Src::Str {
                let Some(at) = steps.next().and_then(|x| x.strip_suffix("++")) else { return };
                counters.push(at.to_string());
            }
            let index = match s.kind {
                Src::Count if srcs.len() == 2 && const_val(&s.e[0]) == Some(0) => true,
                Src::Range if srcs.len() == 1 && matches!(s.e[2].k, TX::Int(1)) => true,
                Src::List | Src::Str => false,
                _ => return,
            };
            if index {
                if let Some(v) = v {
                    f.at = Some(te(TX::Local(v), INT, s.e[0].sp));
                }
                if s.kind == Src::Count {
                    continue;
                }
            }
            let Some((at, end)) = conds.next().and_then(|c| c.split_once(" < ")) else { return };
            if s.kind == Src::Str {
                counters.push(at.to_string());
            } else if counters.last().is_none_or(|c| c != at) {
                return;
            }
            if index {
                f.limits.push(end.to_string());
                continue;
            }
            // what the C loop reads: `v = data[i];` or `v = bg_str_next(text, data, &i);`
            let Some(v) = v else { return };
            let head = format!("{} = ", self.var(v));
            let Some(read) = pre.lines().find_map(|l| l.strip_prefix(&head)) else { return };
            let char = s.kind == Src::Str;
            let (id, n) = (f.id, f.lists.len());
            if char {
                let Some((text, data)) = read.strip_prefix("bg_str_next(").and_then(|x| x.split_once(',')?.1.trim().split_once(',').map(|y| (x.split_once(',').unwrap().0, y.0))) else { return };
                writeln!(f.pre, "const u8* const d{id}_{n} = (const u8*){data}; const i64 n{id}_{n} = cy_s_ascii({text}) ? {end} : 0;").unwrap();
            } else {
                let byte = matches!(self.k(s.e[0].ty), TyK::List(t) if matches!(self.k(t), TyK::Bool | TyK::Int(IntK::U8)));
                let Some(data) = read.strip_suffix(&format!("[{at}];")).filter(|_| byte) else { return };
                writeln!(f.pre, "const u8* const d{id}_{n} = (const u8*)({data}); const i64 n{id}_{n} = {end};").unwrap();
            }
            f.lists.push((String::new(), 0));
            f.loads.push((n, 0));
            f.names.insert(v, Lane { x: format!("x{id}_{n}_0"), char });
        }
        let mut stops = vec![];
        if !b.iter().all(|s| self.search_stmt(&mut f, s, &mut stops).is_some()) || stops.is_empty() || f.lists.is_empty() {
            return;
        }
        f.limits.iter_mut().for_each(|l| *l = format!("{l} - 1"));
        f.lists.iter_mut().for_each(|l| l.1 += 1);
        self.write_search(o, &f, &stops, &counters, false, None);
    }
    fn may_search(&self) -> bool {
        // a list on the graphics card comes back only when the program looks at it (card.rs)
        !self.opt.trace && !self.sites.check && self.sites.on && self.f.loose.is_none() && !self.f.card
    }
    /// A variable or a field of an object that a variable stands for
    fn is_counter(&self, e: &TE) -> bool {
        match &e.k {
            TX::Local(l) => !self.f.locals[*l as usize].flag,
            TX::Global { checked, .. } => !checked,
            TX::Field(b, ..) => matches!(b.k, TX::Local(_)) && self.harmless(e),
            _ => false,
        }
    }

    /// Everything that `c` needs to be true: bounds go into f.limits, tests of bytes into `stops`, turned round.
    fn search_cond(&mut self, f: &mut Find, c: &TE, stops: &mut Vec<Test>) -> Option<()> {
        match &c.k {
            TX::Bool(true) => Some(()),
            TX::And(a, b) => {
                self.search_cond(f, a, stops)?;
                self.search_cond(f, b, stops)
            }
            TX::Cmp(op, a, b) if self.c.t.sh(a.ty) == INT && self.c.t.sh(b.ty) == INT && self.search_bound(f, *op, a, b) => Some(()),
            _ => {
                let x = self.search_test(f, c)?;
                stops.push(x.not());
                Some(())
            }
        }
    }
    /// `i < n`, `i + 1 <= n`, `n > i`, `i != n`: the block stays below n, which is right for all of them
    fn search_bound(&mut self, f: &mut Find, op: CmpOp, a: &TE, b: &TE) -> bool {
        let (op, a, b) = if f.offset(a).is_some() { (op, a, b) } else { (op.flip(), b, a) };
        let (Some(k), true) = (f.offset(a), matches!(op, CmpOp::Lt | CmpOp::Le | CmpOp::Ne)) else { return false };
        if !self.is_steady(f, b) {
            return false;
        }
        let (x, n) = (self.ex(b), format!("m{}_{}", f.id, f.limits.len()));
        // no overflow: a bound below 0 is as good as 0
        writeln!(f.pre, "i64 {n} = {x}; if ({n} < 0) {n} = 0;").unwrap();
        f.limits.push(format!("{n} - {k}"));
        true
    }
    /// A statement of the body: `c = d[i]`, or `if ...: break`
    fn search_stmt(&mut self, f: &mut Find, s: &TS, stops: &mut Vec<Test>) -> Option<()> {
        match &s.k {
            SX::Set(TE { k: TX::Local(l), .. }, v) if self.c.t.sh(v.ty) == BOOL => {
                let x = self.search_test(f, v)?;
                self.may_name(f, *l)?;
                f.tests.insert(*l, x);
                Some(())
            }
            SX::Set(TE { k: TX::Local(l), .. }, v) => {
                let x = self.search_lane(f, v)?;
                self.name_lane(f, *l, x)
            }
            SX::If(c, a, b) if b.is_empty() && leaves(a) => {
                let x = self.search_test(f, c)?;
                stops.push(x);
                Some(())
            }
            _ => None,
        }
    }
    fn name_lane(&mut self, f: &mut Find, l: LocalId, x: Lane) -> Option<()> {
        self.may_name(f, l)?;
        f.names.insert(l, x);
        Some(())
    }
    fn may_name(&self, f: &mut Find, l: LocalId) -> Option<()> {
        let v = &self.f.locals[l as usize];
        f.seen |= !v.name.starts_with('$');
        (v.store == Store::Plain).then_some(())
    }

    /// Does this expression have the same value in every round? It is evaluated in front of the loop, even if no round would do so.
    fn is_steady(&self, f: &Find, e: &TE) -> bool {
        let is_at = |x: &TE| f.at.as_ref().is_some_and(|at| same_place(x, at));
        let mut ok = true;
        stmts::each_expr(e, &mut |x| {
            ok &= match &x.k {
                TX::Local(l) => !f.set.contains(l) && !self.f.locals[*l as usize].flag && !is_at(x),
                TX::Global { checked, .. } => !checked && !is_at(x),
                // another object may be the one with the counter
                TX::Field(_, k, _) => !matches!(f.at.as_ref().map(|at| &at.k), Some(TX::Field(_, m, _)) if m == k),
                TX::Int(_) | TX::Bool(_) | TX::Str(_) | TX::Num(_) | TX::Bin(..) | TX::Cmp(..) | TX::Not(_) | TX::And(..) | TX::Or(..) | TX::Op("len", _) => true,
                _ => false,
            }
        });
        ok && self.harmless(e)
    }

    fn search_test(&mut self, f: &mut Find, e: &TE) -> Option<Test> {
        match &e.k {
            TX::Local(l) if f.tests.contains_key(l) => f.tests.get(l).cloned(),
            TX::Not(x) => Some(self.search_test(f, x)?.not()),
            TX::And(a, b) | TX::Or(a, b) => {
                let (x, y) = (self.search_test(f, a)?, self.search_test(f, b)?);
                Some(x.both(y, matches!(e.k, TX::And(..))))
            }
            TX::Block(b, r) => {
                for s in b {
                    let SX::Set(TE { k: TX::Local(l), .. }, v) = &s.k else { return None };
                    let x = self.search_lane(f, v)?;
                    f.set.insert(*l);
                    self.name_lane(f, *l, x)?;
                }
                self.search_test(f, r)
            }
            _ if self.c.t.sh(e.ty) == BOOL && self.is_steady(f, e) => {
                let x = self.ex(e);
                Some(Test { x: format!("BG_VALL(BG_SCAN_BYTES, {x})"), set: [0; 4] })
            }
            TX::Truthy(x) => {
                let x = self.search_lane(f, x).filter(|x| !x.char)?;
                Some(within(&x.x, 0, 0).not())
            }
            TX::Cmp(op, a, b) => self.search_cmp(f, *op, a, b).or_else(|| self.search_cmp(f, op.flip(), b, a)),
            TX::Op(n, v) if n.starts_with("in.") => {
                let x = self.search_lane(f, &v[0])?;
                let set: Vec<i128> = match &v[1].k {
                    TX::Str(s) if x.char && s.is_ascii() => s.bytes().map(|b| b as i128).collect(),
                    _ if x.char => {
                        let texts = self.elements(&v[1])?;
                        texts.iter().map(|t| if let TX::Str(s) = &t.k { Some(*s.as_bytes().first().filter(|c| s.len() == 1 && c.is_ascii())? as i128) } else { None }).collect::<Option<_>>()?
                    }
                    _ => self.elements(&v[1])?.iter().map(const_val).collect::<Option<_>>()?,
                };
                one_of(&x.x, set)
            }
            TX::Op(n, v) if n.starts_with("str.is") => {
                let x = self.search_lane(f, &v[0]).filter(|x| x.char)?.x;
                let (low, up, digit) = (within(&x, 97, 122), within(&x, 65, 90), within(&x, 48, 57));
                Some(match *n {
                    "str.isdigit" => digit,
                    "str.islower" => low,
                    "str.isupper" => up,
                    "str.isalpha" => within(&format!("({x} | 32)"), 97, 122),
                    "str.isalnum" => within(&format!("({x} | 32)"), 97, 122).both(digit, false),
                    "str.isspace" => within(&x, 9, 13).both(within(&x, 28, 32), false),
                    _ => return None,
                })
            }
            // an element of list[bool]
            TX::Index(..) | TX::Local(_) if self.c.t.sh(e.ty) == BOOL => {
                let x = self.search_lane(f, e).filter(|x| !x.char)?;
                Some(within(&x.x, 0, 0).not())
            }
            _ => None,
        }
    }
    fn search_cmp(&mut self, f: &mut Find, op: CmpOp, a: &TE, b: &TE) -> Option<Test> {
        let char = self.c.t.sh(a.ty) == STR && self.c.t.sh(b.ty) == STR;
        if !char && !(matches!(self.k(a.ty), TyK::Int(_)) && matches!(self.k(b.ty), TyK::Int(_))) {
            return None;
        }
        let known = if let TX::Str(s) = &b.k { s.as_bytes().first().filter(|c| s.len() == 1 && c.is_ascii()).map(|c| *c as i128) } else { const_val(b) };
        if known.is_none() && !self.is_steady(f, b) {
            return None;
        }
        let x = self.search_lane(f, a).filter(|x| x.char == char)?.x;
        if let Some(k) = known {
            let k = k.clamp(-1, 256);
            return Some(match op {
                CmpOp::Eq => within(&x, k, k),
                CmpOp::Ne => within(&x, k, k).not(),
                CmpOp::Lt => within(&x, 0, k - 1),
                CmpOp::Le => within(&x, 0, k),
                CmpOp::Gt => within(&x, k + 1, 255),
                CmpOp::Ge => within(&x, k, 255),
                _ => return None,
            });
        }
        // a value that is known before the loop. When it is no byte, or a text of another length, nothing equals it.
        let narrow = self.c.t.sh(plain(b).ty) == U8;
        if !matches!(op, CmpOp::Eq | CmpOp::Ne) && (char || !narrow) {
            return None;
        }
        let v = self.ex(b);
        let n = format!("v{}_{}", f.id, self.id());
        let is = if char {
            writeln!(f.pre, "const CyS {n} = {v};").unwrap();
            format!("(BG_VIS(BG_SCAN_BYTES, {x}, ==, {n}.a) & BG_VALL(BG_SCAN_BYTES, {n}.b == CY_S_TAG(1)))")
        } else {
            writeln!(f.pre, "const i64 {n} = (i64)({v});").unwrap();
            format!("BG_VIS(BG_SCAN_BYTES, {x}, {}, {n})", if op == CmpOp::Ne { "==" } else { op.symbol() })
        };
        // one byte, most likely
        let is = if char || narrow { is } else { format!("({is} & BG_VALL(BG_SCAN_BYTES, (u64){n} < 256))") };
        let is = Test { x: is, set: [0; 4] };
        Some(if op == CmpOp::Ne { is.not() } else { is })
    }
    /// An expression that is a byte, or a character, in every round
    fn search_lane(&mut self, f: &mut Find, e: &TE) -> Option<Lane> {
        match &e.k {
            TX::Num(x) if matches!(self.k(x.ty), TyK::Int(IntK::U8)) && matches!(self.k(e.ty), TyK::Int(_)) => self.search_lane(f, x),
            TX::Local(l) => f.names.get(l).cloned(),
            TX::Walrus(l, x) => {
                let x = self.search_lane(f, x)?;
                self.name_lane(f, *l, x.clone())?;
                Some(x)
            }
            TX::Op("ord", v) => self.search_lane(f, &v[0]).filter(|x| x.char).map(|x| Lane { char: false, ..x }),
            TX::Bin(op @ (BinOp::And | BinOp::Or | BinOp::Xor), a, b) => {
                let (a, k) = if let Some(k) = const_val(b) { (a, k) } else { (b, const_val(a)?) };
                let x = self.search_lane(f, a).filter(|x| !x.char && (0..256).contains(&k))?;
                let s = match op { BinOp::And => "&", BinOp::Or => "|", _ => "^" };
                Some(Lane { x: format!("({} {s} {k})", x.x), char: false })
            }
            TX::Index(b, i) => {
                let char = self.c.t.sh(b.ty) == STR;
                if !char && !matches!(self.k(b.ty), TyK::List(t) if matches!(self.k(t), TyK::Bool | TyK::Int(IntK::U8))) || !self.is_steady(f, b) || matches!(b.k, TX::Str(_)) {
                    return None;
                }
                let k = f.offset(i)?;
                let x = self.ex(b);
                let n = f.lists.iter().position(|l| l.0 == x).unwrap_or_else(|| {
                    let (id, n) = (f.id, f.lists.len());
                    if char {
                        // only an ASCII text has a character in every byte
                        writeln!(f.pre, "const CyS s{id}_{n} = {x}; const u8* const d{id}_{n} = (const u8*)CY_S_PTR(s{id}_{n}); const i64 n{id}_{n} = !cy_s_short(s{id}_{n}) && cy_s_ascii(s{id}_{n}) ? cy_s_size(s{id}_{n}) : 0;").unwrap();
                    } else {
                        writeln!(f.pre, "const u8* const d{id}_{n} = (const u8*)({x})->data; const i64 n{id}_{n} = CY_LEN({x});").unwrap();
                    }
                    f.lists.push((x, 0));
                    n
                });
                f.lists[n].1 = f.lists[n].1.max(k);
                if !f.loads.contains(&(n, k)) {
                    f.loads.push((n, k));
                }
                Some(Lane { x: format!("x{}_{n}_{k}", f.id), char })
            }
            _ => None,
        }
    }

    /// `at`: the counters, which all have the same value. `back`: the loop may end in front of statements that set variables. Then one round
    /// that was left out is done after all, for their values. `end`: where to go when the end was found.
    fn write_search(&mut self, o: &mut String, f: &Find, stops: &[Test], at: &[String], back: bool, end: Option<&str>) {
        let id = f.id;
        let mut limits = f.limits.clone();
        limits.extend(f.lists.iter().enumerate().map(|(n, l)| format!("n{id}_{n} - {}", l.1)));
        write!(o, "{{ /* the end of the loop */\n{}i64 a{id} = {}, e{id} = {};\n", f.pre, at[0], limits[0]).unwrap();
        for x in &limits[1..] {
            writeln!(o, "if (e{id} > {x}) e{id} = {x};").unwrap();
        }
        let loads: String = f.loads.iter().map(|(n, k)| format!("const BG_VEC(BG_SCAN_BYTES) x{id}_{n}_{k} = BG_VLOAD(BG_SCAN_BYTES, d{id}_{n} + a{id} + {k});\n")).collect();
        let to: String = at.iter().map(|c| format!("{c} = ")).collect();
        let round = if back && f.seen { format!(" - (a{id} > b{id})") } else { String::new() };
        let done = end.map_or("break;".to_string(), |e| format!("{to}a{id}; goto {e};"));
        // the test is a jump, which the processor guesses: the next bytes are read before it knows that nothing was found
        writeln!(o, "if (a{id} >= 0 && a{id} <= (e{id} -= BG_SCAN_BYTES)) {{ const i64 b{id} = a{id}; (void)b{id};\ndo {{\n{loads}const BG_VEC(BG_SCAN_BYTES) s{id} = {};", stops.iter().map(|t| t.x.as_str()).collect::<Vec<_>>().join(" | ")).unwrap();
        writeln!(o, "if (BG_VANY(BG_SCAN_BYTES, s{id})) {{ a{id} += BG_VFIRST(BG_SCAN_BYTES, s{id}); {done} }}\na{id} += BG_SCAN_BYTES;\n}} while (a{id} <= e{id});\n{to}a{id}{round}; }}\n}}").unwrap();
    }
}

impl Find {
    /// The variables that these statements set are not the same in every round.
    fn note_sets(&mut self, b: &[TS]) {
        let set = std::cell::RefCell::new(&mut self.set);
        stmts::deep(b, &mut |e| if let TX::Walrus(l, _) = e.k { set.borrow_mut().insert(l); }, &mut |s| if let SX::Set(TE { k: TX::Local(l), .. }, _) = &s.k { set.borrow_mut().insert(*l); });
    }
    /// `i + 2` as 2
    fn offset(&self, e: &TE) -> Option<i128> {
        let at = self.at.as_ref()?;
        if same_place(e, at) {
            return Some(0);
        }
        match &e.k {
            TX::Bin(BinOp::Add, a, b) if same_place(a, at) => const_val(b).filter(|k| (0..=FAR).contains(k)),
            _ => None,
        }
    }
}

fn plain(e: &TE) -> &TE {
    if let TX::Num(x) = &e.k { plain(x) } else { e }
}
fn same_place(a: &TE, b: &TE) -> bool {
    match (&a.k, &b.k) {
        (TX::Local(x), TX::Local(y)) => x == y,
        (TX::Global { id: x, .. }, TX::Global { id: y, .. }) => x == y,
        (TX::Field(x, i, _), TX::Field(y, k, _)) => i == k && same_place(x, y),
        _ => false,
    }
}
/// Does this block always leave the loop?
fn leaves(b: &[TS]) -> bool {
    match b.last().map(|s| &s.k) {
        Some(SX::Break | SX::Return(_)) => true,
        Some(SX::Expr(TE { k: TX::Op("raise", _), .. })) => true,
        _ => false,
    }
}
/// lo <= x <= hi
fn within(x: &str, lo: i128, hi: i128) -> Test {
    let (lo, hi) = (lo.max(0), hi.min(255));
    let mut set = [0; 4];
    (lo..=hi).for_each(|k| set[k as usize / 64] |= 1 << (k % 64));
    let x = if lo > hi {
        "BG_VALL(BG_SCAN_BYTES, false)".into()
    } else if (lo, hi) == (0, 255) {
        "BG_VALL(BG_SCAN_BYTES, true)".into()
    } else if lo == hi {
        format!("BG_VIS(BG_SCAN_BYTES, {x}, ==, {lo})")
    } else if lo == 0 {
        format!("BG_VIS(BG_SCAN_BYTES, {x}, <=, {hi})")
    } else if hi == 255 {
        format!("BG_VIS(BG_SCAN_BYTES, {x}, >=, {lo})")
    } else {
        format!("BG_VIS(BG_SCAN_BYTES, {x} - {lo}, <=, {})", hi - lo)
    };
    Test { x, set }
}
/// Is x one of these numbers?
fn one_of(x: &str, mut v: Vec<i128>) -> Option<Test> {
    v.retain(|k| (0..256).contains(k));
    v.sort();
    v.dedup();
    let mut ranges: Vec<(i128, i128)> = vec![];
    for k in v {
        match ranges.last_mut() {
            Some(r) if r.1 + 1 == k => r.1 = k,
            _ => ranges.push((k, k)),
        }
    }
    if ranges.len() > RANGES {
        return None;
    }
    ranges.iter().map(|r| within(x, r.0, r.1)).reduce(|a, b| a.both(b, false)).or_else(|| Some(within(x, 1, 0)))
}
