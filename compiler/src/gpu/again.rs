//! `while n < limit and a * a + b * b <= 4.0: a, b = a * a - b * b + cx, 2.0 * a * b + cy; n += 1`: what a round does depends only on the numbers that go from round to round.
//! When all of them have the same bits as after an earlier round, everything since then repeats for ever, and only the counter can still end the loop. So the rounds that are left are
//! not made: the counters go ahead by a multiple of the length of the cycle, and the ordinary loop makes what remains of it. When nobody reads the numbers after the loop,
//! nothing remains.
//!
//! What has to be known, and how:
//! - A round is a function of its numbers (`Found`): it writes only variables, and what it reads besides does not change in the loop. The counter may be read only where the loop is
//!   left. Every number that a round may read before it has set it is compared, by its bits (0.0 and -0.0 are different, a NaN is equal to itself).
//! - Between the two equal states no round has left the loop, and none has a mistake that was not noted: so it is with all the rounds that follow.
//! - Counters go up or down by a constant that fits their type for all rounds, so that they can be calculated. The rounds that are left out count for the limit of rounds.
//!
//! What it costs: loops with few rounds go the ordinary way, and the first 64 rounds of all others are made as ever. Then there are two forms:
//! - A round without jumps for NVIDIA's cards: eight rounds stand one behind the other, which saves more questions about the counter than the comparison after them needs. The remembered
//!   numbers are renewed after 1.5 times as many rounds each time, so that they get into the cycle, however long the way there is (Brent).
//! - Everything else: the ordinary loop, which is only interrupted after 24, 60, 84, ... rounds (`FAR`). These distances have many divisors, and a cycle is found when its length is one of
//!   them, so few comparisons are enough: they take about two of a hundred operations.
//! OpenGL: the second form is right there, too, but AMD's driver of 2026 makes slower code for a short loop as soon as another loop stands before it (a round of mandelbrot takes 40 % longer,
//! whatever is between the two). Loops that repeat gain in spite of that, the others lose. So this way is only taken with CYPRA_GPU_AGAIN=all.
//! In a picture of the Mandelbrot set with 1000 rounds 95 of 100 points inside of it come into a cycle, most of them of up to 16 rounds.
//! CYPRA_GPU_AGAIN=off leaves every loop as it was.
use super::super::analyse::Iv;
use super::*;

/// The first rounds go without a comparison, and a loop that can only have a few more than these is left alone
const FIRST: u32 = 64;
const LEAST: u32 = FIRST + 32;
/// More operations than this are not written several times
const LARGE: u32 = 150;
/// Rounds between two comparisons when there are no jumps
const APART: u32 = 8;
/// ... and otherwise: every length up to 16 divides one of the first ones
const FAR: [u32; 28] = [24, 60, 84, 72, 60, 88, 80, 84, 120, 104, 144, 168, 120, 180, 112, 240, 176, 168, 208, 264, 360, 252, 480, 336, 720, 840, 1680, 2520];
/// Rounds in which a cycle is looked for
const LOOK: u32 = 65536;

/// Is the rule wanted for this text?
fn wanted(ptx: bool) -> bool {
    static WAY: std::sync::OnceLock<String> = std::sync::OnceLock::new();
    match WAY.get_or_init(|| std::env::var("CYPRA_GPU_AGAIN").unwrap_or_default()).as_str() { "off" => false, "all" => true, _ => ptx }
}

/// Rounds that stand one behind the other must calculate as in a loop. NVIDIA's ptxas may join a product and a sum into one instruction, which rounds once instead of twice, unless one of
/// them says how it is rounded. Between two rounds of a loop it cannot do that, so a product that goes into the next round as `r` says it.
pub fn firm(out: &mut String, r: &str) {
    let mut from: Vec<String> = vec![r.to_string()];
    let (mut end, mut places) = (out.len(), vec![]);
    while end > 0 && !from.is_empty() {
        let start = out[..end - 1].rfind('\n').map_or(0, |i| i + 1);
        let line = out[start..end].trim();
        if line.ends_with(':') { break; }
        let mut words = line.trim_end_matches(';').splitn(2, ' ');
        let (op, rest) = (words.next().unwrap_or(""), words.next().unwrap_or(""));
        let mut args = rest.split(", ");
        let to = args.next().unwrap_or("");
        if let Some(i) = from.iter().position(|x| x == to) {
            from.swap_remove(i);
            match op {
                "mul.f32" | "mul.f64" => places.push(start + out[start..end].find("mul.").unwrap() + 3),
                "mov.f32" | "mov.f64" | "neg.f32" | "neg.f64" | "abs.f32" | "abs.f64" | "selp.f32" | "selp.f64" | "selp.b32" | "selp.b64" => from.extend(args.filter(|x| x.starts_with("%f")).map(|x| x.to_string())),
                _ => {}
            }
        }
        end = start;
    }
    for p in places { out.insert_str(p, ".rn"); }
}

/// What goes from round to round
struct Found {
    /// Compared
    state: Vec<Reg>,
    /// Variables that change by a constant in every round, without the variable of a `for`; a copy of the counter is one, too
    counters: Vec<(Reg, i128)>,
    /// Everything that a round changes and that is not a counter
    changed: HashSet<Reg>,
}
/// The loop: `for` with this variable, or `while` with this counter
struct Way<'b> {
    var: Option<Reg>,
    count: Reg,
    limit: E,
    /// `<=` instead of `<`
    same: bool,
    cond: Option<E>,
    body: &'b [KS],
    /// Numbers with a fraction that go into the next round
    firm: Vec<Reg>,
}

fn regs(e: &KE, f: &mut dyn FnMut(Reg)) {
    e.deep(&mut |x| if let KX::Reg(r) | KX::Elem(r, _) = x.k { f(r) });
}
/// A branch that leaves the loop: it may only calculate first
fn exit(b: &[KS]) -> bool {
    matches!(b.last(), Some(KS::Break | KS::Stop)) && b.iter().all(|s| matches!(s, KS::Set(..) | KS::Fail(..) | KS::Break | KS::Stop))
}
/// The round without the branches that leave the loop. None: something else happens in it than calculating with variables
fn stays(b: &[KS], g: &Gen, top: bool) -> Option<Vec<KS>> {
    let mut out = vec![];
    for s in b {
        out.push(match s {
            KS::Set(..) => s.clone(),
            KS::Fresh(_) => continue,
            KS::If(c, x, y) => {
                let side = |b: &Vec<KS>| if top && exit(b) { Some(vec![]) } else { stays(b, g, top) };
                KS::If(c.clone(), side(x)?, side(y)?)
            }
            // an inner loop with few rounds
            KS::For { var, lo, hi, step, body } if short(g.iv(lo), g.iv(hi), *step).is_some() => KS::For { var: *var, lo: lo.clone(), hi: hi.clone(), step: *step, body: stays(body, g, false)? },
            KS::Break | KS::Continue if !top => s.clone(),
            _ => return None,
        })
    }
    Some(out)
}
/// Variables that may be read before the round has set them (`need`)
fn before(b: &[KS], set: &mut HashSet<Reg>, need: &mut HashSet<Reg>) {
    fn look(e: &E, set: &HashSet<Reg>, need: &mut HashSet<Reg>) { regs(e, &mut |r| if !set.contains(&r) { need.insert(r); }) }
    for s in b {
        match s {
            KS::Set(r, e) => { look(e, set, need); set.insert(*r); }
            KS::If(c, x, y) => {
                look(c, set, need);
                let (mut p, mut q) = (set.clone(), set.clone());
                before(x, &mut p, need);
                before(y, &mut q, need);
                *set = p.intersection(&q).copied().collect();
            }
            KS::For { var, lo, hi, body, .. } => {
                look(lo, set, need);
                look(hi, set, need);
                let mut inner = set.clone();
                inner.insert(*var);
                before(body, &mut inner, need);
            }
            _ => {}
        }
    }
}

impl Gen<'_> {
    pub(super) fn again_while(&mut self, c: &E, body: &[KS]) -> bool {
        if !wanted(self.ptx) { return false; }
        let Some(rest) = stays(body, self, true) else { return false };
        let Some((count, limit, same)) = counted(c, &rest) else { return false };
        if self.reg_type(count) != I { return false; }
        // a round that leaves the loop has not counted yet
        let at = body.iter().position(|s| matches!(s, KS::Set(r, _) if *r == count));
        let mut late = false;
        for (i, s) in body.iter().enumerate() {
            walk(std::slice::from_ref(s), &mut |s| late |= matches!(s, KS::Break) && Some(i) > at || matches!(s, KS::Set(r, _) if *r == count) && Some(i) != at, &mut |_| {});
        }
        !late && self.again(&Way { var: None, count, limit, same, cond: Some(c.clone()), body, firm: vec![] }, &rest, None)
    }
    pub(super) fn again_for(&mut self, var: Reg, lo: &E, hi: &E, body: &[KS]) -> bool {
        if !wanted(self.ptx) { return false; }
        let Some(rest) = stays(body, self, true) else { return false };
        self.again(&Way { var: Some(var), count: var, limit: hi.clone(), same: false, cond: None, body, firm: vec![] }, &rest, Some(lo))
    }

    /// Is a round a function of the numbers that it leaves behind? `rest`: the round as long as nothing ends the loop
    fn found(&self, w: &Way, rest: &[KS]) -> Option<Found> {
        let mut sets: HashMap<Reg, u32> = HashMap::new();
        walk(rest, &mut |s| if let KS::Set(r, _) | KS::For { var: r, .. } = s { *sets.entry(*r).or_default() += 1 }, &mut |_| {});
        // lists of the program: only those that nothing on the card changes, under no name
        let mut written = HashSet::new();
        walk(&self.k.body, &mut |s| if let KS::Store(b, ..) | KS::Aug(b, ..) | KS::Fetch(_, b, ..) | KS::Tell(b, ..) | KS::Told(_, b, _) = s { written.insert(*b); }, &mut |_| {});
        let (mut fine, mut reads) = (true, HashMap::<Reg, u32>::new());
        let mut look = |e: &KE| match &e.k {
            KX::Reg(r) | KX::Elem(r, _) => *reads.entry(*r).or_default() += 1,
            KX::Load(b, ..) => fine &= w.var.is_none() && written.iter().all(|x| x != b && self.k.bufs[*x].elem != self.k.bufs[*b].elem),
            // a generator of random numbers comes back after thousands of millions of rounds
            KX::Bin(BinOp::WMul | BinOp::Xor, ..) => fine = false,
            _ => {}
        };
        walk(rest, &mut |_| {}, &mut look);
        if let Some(c) = &w.cond { c.deep(&mut look); }
        // x = x + 1, or x = n + 1 for the counter n
        let mut counters = vec![];
        for s in rest {
            let KS::Set(q, e) = s else { continue };
            let (from, by) = match &e.k {
                KX::Reg(r) => (*r, 0),
                KX::Bin(op @ (BinOp::Add | BinOp::Sub), a, b) => match (&a.k, b.as_int(), &b.k, a.as_int()) {
                    (KX::Reg(r), Some(v), ..) => (*r, if *op == BinOp::Add { v } else { -v }),
                    (_, _, KX::Reg(r), Some(v)) if *op == BinOp::Add => (*r, v),
                    _ => continue,
                },
                _ => continue,
            };
            let KT::Int(_) = self.k.regs[*q].t else { continue };
            if sets[q] != 1 || by.abs() > 1 << 20 { continue; }
            let step = if from == *q { by } else if from == w.count { 1 } else { continue };
            // (the question whether it fits stays out of the loop: then no round can fail in it)
            let old: Iv = self.p.regs[from]?;
            if !within((old.0 + by, old.1 + by), self.k.regs[*q].t.range()) { continue; }
            *reads.get_mut(&from).unwrap() -= 1;
            counters.push((*q, step));
        }
        if w.var.is_none() { *reads.get_mut(&w.count)? -= 1; } // (`n < limit`)
        counters.retain(|(q, _)| reads.get(q).copied().unwrap_or(0) == 0 || *q == w.count);
        if reads.get(&w.count).copied().unwrap_or(0) != 0 || w.var.is_none() && !counters.contains(&(w.count, 1)) { return None; }
        let changed: HashSet<Reg> = sets.keys().copied().filter(|r| *r != w.count && !counters.iter().any(|c| c.0 == *r)).collect();
        // a copy that is read in the loop has been taken for one that is not: the numbers of a round depend on the counter
        walk(rest, &mut |s| if let KS::Set(q, e) = s { if !counters.iter().any(|c| c.0 == *q) { regs(e, &mut |r| fine &= r != w.count) } }, &mut |_| {});
        let (mut set, mut need) = (HashSet::new(), HashSet::new());
        if let Some(c) = &w.cond { regs(c, &mut |r| { need.insert(r); }); }
        before(rest, &mut set, &mut need);
        let mut state: Vec<Reg> = need.into_iter().filter(|r| changed.contains(r)).collect();
        state.sort();
        // time += dt in every round: this number is always a new one, and with it the state
        for s in rest {
            let KS::Set(q, e) = s else { continue };
            if let (true, KX::Bin(BinOp::Add | BinOp::Sub, a, b)) = (state.contains(q) && sets[q] == 1, &e.k) {
                let mut fixed = true;
                for x in [a, b] { regs(x, &mut |r| fixed &= r == *q || !sets.contains_key(&r)); }
                fine &= !fixed || !matches!(a.k, KX::Reg(r) if r == *q) && !matches!(b.k, KX::Reg(r) if r == *q);
            }
        }
        fine &= !state.is_empty() && state.len() <= 12 && state.iter().all(|r| self.k.regs[*r].len == 0);
        // what all iterations add up is not theirs
        fine &= !self.k.sums.iter().any(|s| sets.contains_key(&s.reg));
        fine.then_some(Found { state, counters, changed })
    }

    fn again(&mut self, w: &Way, rest: &[KS], lo: Option<&E>) -> bool {
        if self.k.stage != Stage::Loop || self.team.is_some() || self.mask.is_some() { return false; }
        let first = match (lo, self.p.regs[w.count]) { (Some(e), _) => self.iv(e), (_, Some(v)) => v, _ => return false };
        let last = self.iv(&w.limit);
        if of_range(&[first, last, self.p.regs[w.count].unwrap_or(first)]) != Some(I) { return false; }
        let Some(f) = self.found(w, rest) else { return false };
        let w = &Way { firm: if self.ptx { f.state.iter().copied().filter(|r| self.k.regs[*r].t.is_float()).collect() } else { vec![] }, limit: w.limit.clone(), cond: w.cond.clone(), ..*w };
        // does somebody read the numbers after the loop?
        let (mut all, mut mine): (HashMap<Reg, u32>, HashMap<Reg, u32>) = Default::default();
        walk(&self.k.body, &mut |_| {}, &mut |e| if let KX::Reg(q) = e.k { *all.entry(q).or_default() += 1 });
        let mut own = |e: &KE| if let KX::Reg(q) = e.k { *mine.entry(q).or_default() += 1 };
        walk(w.body, &mut |_| {}, &mut own);
        for e in w.cond.iter().chain(w.var.map(|_| &w.limit)).chain(lo) { e.deep(&mut own); }
        // (inside of another loop they may be needed again)
        let mut kept: HashSet<Reg> = all.iter().filter(|(q, k)| self.loops > 0 || mine.get(q) != Some(k)).map(|x| *x.0).collect();
        kept.insert(w.count);
        let alive = f.changed.iter().any(|r| kept.contains(r));

        let masked = self.masked_rounds(w, &kept, 0, "0", 1, true);
        // A comparison may take two of a hundred operations: for short rounds the distances are longer. (NVIDIA's ptxas makes 25 to 35 instructions of one with what is around it.)
        let work = effort(rest) + w.cond.as_ref().map_or(0, |c| effort(&[KS::Set(0, c.clone())]));
        let longer = if masked { 1 } else { ((f.state.len() as u32 * 2 + 30) * 50).div_ceil(work * 60) };
        if longer > 8 || last.1 - first.0 < (LEAST * longer) as i128 { return false; }

        // `for` has to look at the clock only when nobody knows how many rounds it makes
        let long = w.var.is_none() || self.rounds && short(first, last, 1).is_none();
        self.prepare(&lo.into_iter().chain([&w.limit]).collect::<Vec<_>>(), &[]);
        let begin = lo.map(|e| self.as_(e, I));
        let site = if long { self.site(Fault::Rounds, lo.unwrap_or(w.cond.as_ref().unwrap_or(&w.limit)).sp) } else { String::new() };
        let over = if long { self.over() } else { "" };
        let limit = self.as_(&w.limit, I);
        self.n += 1;
        let n = self.n;
        let c = if w.var.is_some() { format!("i{n}") } else { self.reg(w.count) };
        let cmp = if w.same { "<=" } else { "<" };
        match begin {
            Some(b) => writeln!(self.out, "{{ int {c} = {b}, h{n} = {limit}, from{n} = {c};"),
            None => writeln!(self.out, "{{ int h{n} = {limit}, from{n} = {c};"),
        }.unwrap();
        let ask = |g: &mut Self| {
            let same: Vec<String> = f.state.iter().map(|r| {
                let (t, a, b) = (g.reg_type(*r), g.reg(*r), format!("old{n}x{r}"));
                match t {
                    F => format!("floatBitsToUint({a}) == floatBitsToUint({b})"),
                    D if g.ptx => format!("packUint2x32(unpackDouble2x32({a})) == packUint2x32(unpackDouble2x32({b}))"),
                    D => format!("unpackDouble2x32({a}) == unpackDouble2x32({b})"),
                    L | UL => format!("{}({a}, {b})", g.help(if t == L { "eqL" } else { "eqUL" })),
                    _ => format!("{a} == {b}"),
                }
            }).collect();
            writeln!(g.out, "same{n} = {};", same.join(" && ")).unwrap();
        };
        let remember = |g: &mut Self, new: bool| for r in &f.state {
            let (t, a) = (g.reg_type(*r).name(), g.reg(*r));
            writeln!(g.out, "{}old{n}x{r} = {a};", if new { format!("{t} ") } else { String::new() }).unwrap();
        };
        // The first rounds as ever: `while` makes four without a jump where it can (`several`). A loop that ends in them has two or three questions more than the ordinary one
        let fours = masked && w.var.is_none();
        let (few, least) = (FIRST * longer, LEAST * longer);
        if fours {
            writeln!(self.out, "bool on{n} = true;\nuint left{n} = {c} < h{n} ? uint(h{n}) - uint({c}) : 0u;\nint to{n} = {c} + int(min(left{n}, {few}u) & 4294967292u);\nwhile (on{n} && {c} != to{n}) {{").unwrap();
            self.masked_rounds(w, &kept, n, &c, 4, false);
            writeln!(self.out, "}}\nif (on{n}) {{\nbool same{n} = false;\nif (left{n} >= {least}u) {{").unwrap();
        } else {
            let one = w.same as u32;
            writeln!(self.out, "bool big{n} = {c} < h{n} && uint(h{n}) - uint({c}) >= {least}u;\nint to{n} = big{n} ? {c} + {} : h{n};", few - one).unwrap();
            self.rounds_to(w, &c, &format!("({c} {cmp} to{n})"));
            writeln!(self.out, "if (big{n} && {c} == {}) {{\nbool on{n} = true, same{n} = false;\nuint left{n} = uint(h{n}) - uint(from{n});\n{{", if w.same { format!("to{n} + 1") } else { format!("to{n}") }).unwrap();
        }
        if masked {
            let low = APART - 1;
            writeln!(self.out, "int end{n} = {c} + int(min(left{n} - {few}u, {LOOK}u) & {}u), mark{n} = {c};", !low).unwrap();
            remember(self, true);
            writeln!(self.out, "while (on{n} && {c} != end{n}) {{ mark{n} = {c};").unwrap();
            remember(self, false);
            writeln!(self.out, "to{n} = {c} + int(min(uint(end{n}) - uint({c}), (((uint({c}) - uint(from{n})) >> 1) | {low}u) + 1u));\nwhile (true) {{").unwrap();
            self.masked_rounds(w, &kept, n, &c, APART / 2, false);
            writeln!(self.out, "if (!on{n}) break;").unwrap();
            self.masked_rounds(w, &kept, n, &c, APART - APART / 2, false);
            ask(self);
            writeln!(self.out, "if (!on{n} || same{n} || {c} == to{n}) break; }}\nsame{n} = on{n} && same{n};").unwrap();
        } else {
            if !self.tables.contains("again_[") { writeln!(self.tables, "const int again_[{0}] = int[{0}]({1});", FAR.len(), FAR.map(|x| x.to_string()).join(", ")).unwrap(); }
            writeln!(self.out, "int end{n} = {c} + int(min(left{n} - {few}u, {LOOK}u)), mark{n} = {c}, next{n} = 0;").unwrap();
            remember(self, true);
            let far = if longer > 1 { format!("again_[next{n}] * {longer}") } else { format!("again_[next{n}]") };
            writeln!(self.out, "while (true) {{ int far{n} = {far}; if (end{n} - {c} < far{n}) break;\nto{n} = {c} + far{n}; mark{n} = {c};").unwrap();
            remember(self, false);
            self.rounds_to(w, &c, &format!("({c} < to{n})"));
            writeln!(self.out, "if ({c} != to{n}) {{ on{n} = false; break; }}").unwrap();
            ask(self);
            writeln!(self.out, "next{n} = next{n} < {} ? next{n} + 1 : {};", FAR.len() - 1, FAR.len() - 4).unwrap();
        }
        writeln!(self.out, "if (same{n}) break; }}\nif (same{n}) {{ uint skip{n} = uint(h{n}) - uint({c}){};", if w.same { " + 1u" } else { "" }).unwrap();
        if alive { writeln!(self.out, "skip{n} -= skip{n} % (uint({c}) - uint(mark{n}));").unwrap(); }
        writeln!(self.out, "{c} = int(uint({c}) + skip{n});").unwrap();
        for (q, by) in f.counters.iter().filter(|x| x.0 != w.count) {
            let (t, q) = (self.reg_type(*q), self.reg(*q));
            let add = if t.long() { format!("{}(int64_t(skip{n}) * {})", t.name(), int_text(*by, L)) } else { format!("{}(skip{n} * {}u)", t.name(), *by as i32 as u32) };
            writeln!(self.out, "{q} = {}(uint{}({q}) + uint{}({add}));", t.name(), if t.long() { "64_t" } else { "" }, if t.long() { "64_t" } else { "" }).unwrap();
        }
        self.out.push_str("} }\n");

        // the ordinary loop makes what is left
        if long {
            // (the rounds that were left out count, too)
            writeln!(self.out, "turn_ += int(min(uint({c}) - uint(from{n}), 134217729u)); from{n} = {c};\nif (on{n}) while ({c} {cmp} h{n}) {{ int part{n} = h{n}; if (uint(h{n}) - uint({c}) > {CHUNK}u) part{n} = {c} + {CHUNK};").unwrap();
            self.rounds_to(w, &c, &format!("({c} {cmp} part{n})"));
            writeln!(self.out, "if ({over}({c} - from{n})) {{ e_ = min(e_, {site}); return; }}\nfrom{n} = {c};\nif ({c} {cmp} part{n} || part{n} >= h{n}) break; }} }}\nif ({over}({c} - from{n})) {{ e_ = min(e_, {site}); return; }}").unwrap();
        } else {
            writeln!(self.out, "if (on{n}) {{").unwrap();
            self.rounds_to(w, &c, &format!("({c} {cmp} h{n})"));
            self.out.push_str("} }\n");
        }
        self.out.push_str("}\n");
        true
    }
    /// The question of a `while` without its counter: that one is `limit`
    fn question(&mut self, w: &Way, limit: &str) -> Option<String> {
        let c = w.cond.as_ref()?;
        self.lower_limit = Some((w.count, w.limit.clone(), limit.into()));
        let c = self.ex(c).0;
        self.lower_limit = None;
        Some(c)
    }
    /// The variable of a `for` is a number of its own; the round sees a copy
    fn copy(&mut self, w: &Way, c: &str) -> String {
        let Some(v) = w.var else { return String::new() };
        let t = self.reg_type(v);
        format!("{} {} = {};", t.name(), self.reg(v), conv(c, I, t))
    }
    /// The ordinary loop, as long as `end`
    fn rounds_to(&mut self, w: &Way, c: &str, end: &str) {
        self.loops += 1;
        let copy = self.copy(w, c);
        match self.question(w, end) {
            Some(q) => writeln!(self.out, "while ({q}) {{"),
            None => writeln!(self.out, "for (; {}; {c} += 1) {{ {copy}", &end[1..end.len() - 1]),
        }.unwrap();
        self.block(w.body);
        self.loops -= 1;
        self.out.push_str("}\n");
    }
    /// Rounds without a jump, as in `several`: `on` knows whether they still count. False: this loop cannot be written like that. `try_`: only this is asked
    fn masked_rounds(&mut self, w: &Way, kept: &HashSet<Reg>, n: u32, c: &str, times: u32, try_: bool) -> bool {
        let quiet = |b: &[KS]| b.iter().all(|s| matches!(s, KS::Set(q, _) if self.k.regs[*q].len == 0));
        // `for`: after some calculations the only way out, or none
        let (pre, ask, post) = match w.var {
            None => (&w.body[..0], None, w.body),
            Some(_) => match w.body.iter().position(|s| !matches!(s, KS::Set(..))) {
                None => (w.body, None, &w.body[..0]),
                Some(at) => {
                    let KS::If(q, x, y) = &w.body[at] else { return false };
                    let Some((KS::Break, last)) = x.split_last() else { return false };
                    if !y.is_empty() { return false; }
                    (&w.body[..at], Some((q.clone(), last)), &w.body[at + 1..])
                }
            },
        };
        if try_ {
            let mut plain = self.ptx && w.body.len() <= 12 && effort(w.body) <= LARGE && quiet(pre) && quiet(post) && ask.as_ref().map_or(true, |x| quiet(x.1));
            let mut look = |e: &KE| plain &= !matches!(e.k, KX::Load(..) | KX::Elem(..));
            walk(w.body, &mut |_| {}, &mut look);
            w.cond.iter().for_each(|c| c.deep(&mut look));
            if !plain { return false; }
        }
        let (mark, asked) = (self.out.len(), self.asked);
        self.loops += 1;
        // without a way out there is nothing to ask, and every round counts
        let open = w.var.is_some() && ask.is_none();
        for _ in 0..times {
            let copy = self.copy(w, c);
            writeln!(self.out, "{{ {copy}").unwrap();
            let masks = |g: &mut Self, on: Option<String>| { g.masked = on.as_ref().map(|_| kept.clone()); g.mask = on; };
            if !open { masks(self, Some(format!("on{n}"))); }
            self.block(pre);
            masks(self, None);
            self.places.push(HashMap::new());
            match &ask {
                Some((q, last)) => {
                    // what happens on the way out happens once
                    self.prepare(&[q], &[]);
                    let q = self.ex(q).0;
                    self.n += 1;
                    let off = format!("off{}", self.n);
                    writeln!(self.out, "bool {off} = on{n} && {q};").unwrap();
                    self.places.pop();
                    // (all of its variables: a round that stays must not see any of this)
                    self.mask = Some(off.clone());
                    self.block(last);
                    masks(self, None);
                    writeln!(self.out, "on{n} = on{n} && !{off};").unwrap();
                }
                None => {
                    if let Some(q) = self.question(w, "true") { writeln!(self.out, "on{n} = on{n} && {q};").unwrap(); }
                    self.places.pop();
                }
            }
            masks(self, Some(format!("on{n}")));
            self.block(post);
            masks(self, None);
            if open { writeln!(self.out, "{c} += 1;").unwrap(); } else if w.var.is_some() { writeln!(self.out, "{c} = on{n} ? {c} + 1 : {c};").unwrap(); }
            for r in &w.firm { writeln!(self.out, "firm_({});", self.reg(*r)).unwrap(); }
            self.out.push_str("}\n");
        }
        self.loops -= 1;
        let fine = open || self.asked == asked; // otherwise something can go wrong in a round that does not count
        if try_ { self.out.truncate(mark); }
        fine
    }
}
