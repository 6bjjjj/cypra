//! `for k in range(start[i], start[i + 1]): s += value[k] * x[column[k]]` for every i: rows of different lengths, one after the other in memory (NVIDIA's cards only). When
//! every thread takes a row, neighbours read from places that are far apart, and the shortest row waits for the longest one. So a block takes its rows together, in windows
//! of ROOM numbers: its threads share the numbers of a window evenly, four neighbours with one load, and put the results into shared memory; then every thread adds what
//! belongs to its own row, in the order of the program, and carries its sum into the next window. So rows of every length work, and a small room is enough: several blocks
//! fit into one unit of the card and work while others wait.
//!
//! What makes it right: every row of the block lies inside of the numbers from the start of its first row to the end of its last one (tested by its own thread), the rows
//! have no gaps between them (known, or tested), and nothing is written before the last window is done. An index that is wrong anywhere sends the whole block to the
//! ordinary loop, which has not lost anything yet and finds out which index it was.
use super::*;

/// Numbers of a window: two times four for each of 256 threads. More were slower on a T4: too many reads from random places are under way then
const ROOM: u32 = 2048;
/// A block with more numbers, 512 for each row, takes the ordinary loop: when one row fills whole windows, one thread adds and the others wait for it, while in the ordinary
/// loop all of them read. (That one looks at the clock, too; here no thread is busy for long)
const MOST: u32 = 1 << 17;
/// The first number of a window has a number that is a multiple of this: 128 bytes, a line of the cache
const LINE: u32 = 32;

/// CYPRA_PTX_ROWS=off: every thread takes a row of its own, as everywhere else. load: the numbers of the rows stay in the caches like all others.
/// Otherwise what is read once, in order, is the first to leave them again (.cs): a T4 has 4 MB, and what the rows look up at random needs them. 1.68 ms become 0.99
fn way(name: &str) -> bool { std::env::var("CYPRA_PTX_ROWS").is_ok_and(|v| v == name) }

pub(super) struct Rows<'a> {
    at: usize,
    var: Reg,
    lo: &'a E,
    hi: &'a E,
    /// Statements of a round that make numbers, all depending only on the variable of the loop; then what is added (or multiplied) to `sum`
    body: &'a [KS],
    sum: Reg,
    op: BinOp,
    what: &'a E,
}
pub(super) fn pattern<'a>(k: &'a Kernel, p: &Plan) -> Option<Rows<'a>> {
    if way("off") || k.axes.len() != 1 || k.stage != Stage::Loop || !k.sums.is_empty() || k.regs.iter().any(|r| r.len > 0) { return None; }
    let at = k.body.iter().position(|s| matches!(s, KS::For { .. }))?;
    let (pre, post) = (&k.body[..at], &k.body[at + 1..]);
    let KS::For { var, lo, hi, step: 1, body } = &k.body[at] else { return None };
    if !pre.iter().all(|s| matches!(s, KS::Set(..) | KS::Fresh(_))) || !post.iter().all(|s| matches!(s, KS::Set(..) | KS::Store(..) | KS::Fresh(_))) { return None; }
    // the same numbers for every row: that is a loop over all pairs. And when the program calculates the bounds, the rows are alike, and nobody waits for a longer one
    if !pair::varies(k, p, &[lo, hi]) || bounds(pre, lo, hi).1.is_empty() { return None; }
    let (last, temps) = body.split_last()?;
    let KS::Set(s, e) = last else { return None };
    let is_s = |x: &E| matches!(x.k, KX::Reg(q) if q == *s);
    let (op, what) = match &e.k {
        KX::Bin(op @ (BinOp::Add | BinOp::Mul), a, b) if is_s(a) => (*op, b),
        KX::Bin(BinOp::Add, a, b) if is_s(b) => (BinOp::Add, a),
        KX::Fun("plus_", v) => (BinOp::Add, &v[1]),
        _ => return None,
    };
    if k.regs[*s].t != KT::F32 || what.t != KT::F32 || !temps.iter().all(|s| matches!(s, KS::Set(..) | KS::Fresh(_))) { return None; }
    let mut made: HashSet<Reg> = HashSet::from([*var]);
    let (mut fine, mut reads) = (true, false);
    for t in temps {
        let KS::Set(q, e) = t else { continue };
        e.deep(&mut |x| match x.k { KX::Reg(r) => fine &= made.contains(&r), _ => {} });
        if q == s { return None; }
        made.insert(*q);
    }
    what.deep(&mut |x| match x.k { KX::Reg(r) => fine &= made.contains(&r), _ => {} });
    let mut outside = |e: &KE| if let KX::Reg(r) = e.k { fine &= !made.contains(&r) };
    walk(pre, &mut |_| {}, &mut outside);
    walk(post, &mut |_| {}, &mut outside);
    lo.deep(&mut outside);
    hi.deep(&mut outside);
    // numbers that the loop writes cannot be read together with those of other rows
    walk(body, &mut |_| {}, &mut |e| if let KX::Load(b, ..) = e.k { reads = true; fine &= !p.writes[b] });
    (fine && reads).then_some(Rows { at, var: *var, lo, hi, body, sum: *s, op, what })
}
/// The statements that the bounds of a row are made from, and the lists that they come out of
fn bounds<'a>(pre: &'a [KS], lo: &E, hi: &E) -> (Vec<&'a KS>, HashSet<usize>) {
    let (mut wanted, mut lists, mut need): (HashSet<Reg>, HashSet<usize>, Vec<&KS>) = Default::default();
    let mut look = |e: &E, wanted: &mut HashSet<Reg>| e.deep(&mut |x| match x.k { KX::Reg(r) => drop(wanted.insert(r)), KX::Load(b, ..) => drop(lists.insert(b)), _ => {} });
    look(lo, &mut wanted);
    look(hi, &mut wanted);
    for s in pre.iter().rev() { if let KS::Set(r, e) = s { if wanted.contains(r) { look(e, &mut wanted); need.insert(0, s); } } }
    (need, lists)
}
/// The products go through shared memory before they are added, so they are rounded by themselves. The ordinary loop, which some blocks take, has to do the same instead of
/// making one instruction of a product and a sum: the result of a row must not depend on the other rows of its block.
pub(super) fn apart(k: &Kernel, p: &Plan) -> Option<Kernel> {
    let r = pattern(k, p)?;
    let (at, sum, what) = (r.at, r.sum, r.what.clone());
    if r.op != BinOp::Add { return None; }
    let mut out = k.clone();
    let KS::For { body, .. } = &mut out.body[at] else { return None };
    let KS::Set(_, e) = body.last_mut()? else { return None };
    *e = ke(KX::Fun("plus_", vec![ke(KX::Reg(sum), KT::F32, e.sp), what]), KT::F32, e.sp);
    Some(out)
}

impl Gen<'_> {
    /// e = the variable of the parallel loop + this number
    fn step_from(&self, e: &E) -> Option<i128> {
        match &e.k {
            KX::Reg(r) if *r == self.k.axes[0].reg => Some(0),
            KX::Reg(r) => self.def(*r).and_then(|d| self.step_from(&d)),
            KX::Num(x) if x.t.is_int() => self.step_from(x),
            KX::Bin(BinOp::Add, a, b) => match (a.as_int(), b.as_int()) { (_, Some(n)) => Some(self.step_from(a)? + n), (Some(n), _) => Some(self.step_from(b)? + n), _ => None },
            KX::Bin(BinOp::Sub, a, b) => Some(self.step_from(a)? - b.as_int()?),
            _ => None,
        }
    }
    /// Is `hi` of a row always `lo` of the next one, because both come out of the same list, one place further?
    fn chained(&self, lo: &E, hi: &E) -> bool {
        let own = |e: &E| match &e.k { KX::Reg(r) => self.def(*r), _ => None };
        if let Some(d) = own(lo) { return self.chained(&d, hi); }
        if let Some(d) = own(hi) { return self.chained(lo, &d); }
        match (&lo.k, &hi.k) {
            (KX::Num(a), KX::Num(b)) => lo.t == hi.t && a.t == b.t && a.t.is_int() && self.chained(a, b),
            (KX::Load(a, p, i), KX::Load(b, q, j)) if a == b && i == j && p.index.len() == 1 && q.index.len() == 1 => matches!((self.step_from(&p.index[0]), self.step_from(&q.index[0])), (Some(x), Some(y)) if y == x + 1),
            _ => false,
        }
    }
    fn zeros(&mut self, regs: &[Reg]) -> String {
        regs.iter().map(|r| { let t = self.reg_type(*r); self.kind(t); format!("{} {} = {};\n", t.name(), self.reg(*r), match t { B => "false".into(), F | D => "0.0".into(), m => int_text(0, m) }) }).collect()
    }
    /// A bound of another row of the block: `at` is the number of the row, `into` gets the bound; odd_ says that it is no place in memory
    fn bound(&mut self, need: &[&KS], e: &E, at: &str, first: &str, into: &str) -> String {
        let axis = &self.k.axes[0];
        let (t, name) = (self.reg_type(axis.reg).name(), self.reg(axis.reg));
        let mut regs = vec![];
        for s in need { if let KS::Set(r, _) = s { if !regs.contains(r) { regs.push(*r) } } }
        let head = format!("{{ uint at_0 = {at};\n{t} {name} = {first};\n{}", self.zeros(&regs));
        self.places.push(HashMap::new());
        for s in need { self.plain_stmt(s); }
        self.prepare(&[e], &[]);
        let v = self.as_(e, L);
        self.places.pop();
        format!("{head}{}int64_t l_ = {v};\nif (l_ < 0L || l_ > {}L) odd_ = true;\n{into} = int(l_); }}\n", std::mem::take(&mut self.out), i32::MAX as u32 - 2 * ROOM)
    }

    /// The text for loops of this kind; None: the ordinary one is right for this loop
    pub(super) fn gathered(&mut self, first: &[String]) -> Option<String> {
        let k = self.k;
        if !self.ptx || !self.collects.is_empty() || self.p.wide { return None; }
        let Rows { at, var, lo, hi, body, sum, op, what } = pattern(k, self.p)?;
        let (pre, post, temps) = (&k.body[..at], &k.body[at + 1..], &body[..body.len() - 1]);
        // other threads read the bounds of a row, too, so nobody may write there
        let (need, lists) = bounds(pre, lo, hi);
        if lists.iter().any(|b| self.p.writes[*b]) { return None; }
        let q = self.quick_places(var, body, I).unwrap_or_default();
        let old = std::mem::take(&mut self.out);
        self.kind(L);
        self.shared.push_str(&format!("shared float gather_[{ROOM}];\n"));

        let mut o = String::from("uint t_ = (gl_WorkGroupID.y * w_[8] + gl_WorkGroupID.x) * uint(GROUP), all_ = w_[1] - w_[0], me_ = gl_LocalInvocationID.x;\nif (t_ < all_ && w_[7] == 1u) {\n");
        let mut used: Vec<Reg> = vec![sum];
        for b in [pre, post] { walk(b, &mut |s| if let KS::Set(r, _) = s { if !used.contains(r) { used.push(*r) } }, &mut |_| {}); }
        let axis = &k.axes[0];
        writeln!(o, "bool have_ = t_ + me_ < all_, odd_ = false; uint at_0 = t_ + me_ + w_[0];\n{} {} = {};\n{}int k0_ = 0, k1_ = 0, lo_ = 0, hi_ = 0;", self.reg_type(axis.reg).name(), self.reg(axis.reg), first[0], self.zeros(&used)).unwrap();
        o.push_str(&self.bound(&need, lo, "t_ + w_[0]", &first[0], "k0_"));
        o.push_str(&self.bound(&need, hi, "t_ + w_[0] + min(all_ - t_, uint(GROUP)) - 1u", &first[0], "k1_"));
        write!(o, "bool fine_ = !odd_ && k1_ >= k0_ && uint(k1_ - k0_) <= {MOST}u").unwrap();
        // the places that every round reads, for all rounds of the block at once; without a round there is nothing to test
        for (_, d, b, p, rest) in &q {
            let size = match p.dims.get(*d) { Some(x) => self.as_(x, U), None => format!("len{b}") };
            let mut sum = String::new();
            for (e, minus) in rest { let v = self.as_(e, L); write!(sum, " {} {v}", if *minus { "-" } else { "+" }).unwrap(); }
            write!(o, " && (k0_ == k1_ || int64_t(k0_){sum} >= 0L && int64_t(k1_){sum} <= int64_t({size}))").unwrap();
        }
        // up to here all threads of the block know the same. Now the row of each one
        o.push_str(";\nif (fine_) {\nif (have_) {\n");
        self.places.push(HashMap::new());
        for s in pre { self.plain_stmt(s); }
        self.prepare(&[lo, hi], &[]);
        let (l, h) = (self.as_(lo, L), self.as_(hi, L));
        o.push_str(&std::mem::take(&mut self.out));
        writeln!(o, "int64_t l_ = {l}, u_ = {h};\nodd_ = l_ < int64_t(k0_) || u_ < l_ || u_ > int64_t(k1_); lo_ = int(l_); hi_ = int(u_);\n}}").unwrap();
        self.places.pop();
        if !self.chained(lo, hi) {
            // without a gap between the rows the threads read nothing that belongs to no row
            o.push_str("if (have_ && me_ > 0u) { int before_ = 0;\n");
            o.push_str(&self.bound(&need, hi, "t_ + me_ - 1u + w_[0]", &first[0], "before_"));
            o.push_str("if (before_ != lo_) odd_ = true; }\n");
        }
        // lists that are read at k itself: four neighbours are one load, when their address is a multiple of 16
        let mut wide: Vec<(usize, u32, Vec<(usize, u32, KT)>)> = vec![]; // list, size of an element, and the numbers in it: number, place, type
        let mut have: HashMap<(usize, usize), String> = HashMap::new();
        walk(body, &mut |_| {}, &mut |e| if let KX::Load(b, p, leaf) = &e.k {
            let mut i = &p.index[0];
            while let KX::Num(x) = &i.k { if !x.t.is_int() { break; } i = x; }
            let sure = self.p.free.get(&at_(p)).is_some_and(|v| v.iter().all(|x| *x)) || q.iter().any(|x| x.0 == at_(p));
            let (size, l) = (k.bufs[*b].size, &k.bufs[*b].leaves[*leaf]);
            let fits = l.t.size() == 4 && size % 4 == 0 && l.at % 4 == 0 && size <= 64 || size == 8 && l.t.size() == 8 && matches!(l.t, KT::Int(_));
            if p.index.len() != 1 || !matches!(i.k, KX::Reg(r) if r == var) || !sure || !fits { return; }
            have.insert((at_(p), *leaf), format!("z{b}_{leaf}_"));
            let n = wide.iter().position(|x| x.0 == *b).unwrap_or_else(|| { wide.push((*b, size, vec![])); wide.len() - 1 });
            if !wide[n].2.iter().any(|x| x.0 == *leaf) { wide[n].2.push((*leaf, l.at, l.t)); }
        });
        let load = if way("load") { "load" } else { "stream" };
        let mut fetch = String::new();
        for (b, size, leaves) in &wide {
            for (leaf, _, t) in leaves { writeln!(fetch, "{} z{b}_{leaf}_[4];", if t.size() == 8 { "uint64_t" } else { "uint" }).unwrap(); }
            let long = leaves[0].2.size() == 8;
            let (n, w, view) = if long { (2, 8, "l") } else { (4, 4, "b") };
            for g in 0..4 * size / 16 {
                // the bytes 16 * g ... of the four elements
                let part: Vec<Option<String>> = (0..n).map(|m| { let far = 16 * g + m * w; leaves.iter().find(|x| x.1 == far % size).map(|x| format!("z{b}_{}_[{}]", x.0, far / size)) }).collect();
                if part.iter().all(|x| x.is_none()) { continue; }
                let part: Vec<String> = part.into_iter().map(|x| x.unwrap_or_else(|| if long { "none2_" } else { "none_" }.into())).collect();
                // elements that these bytes are part of: when one of them is a number of the block, this memory is there
                let (from, to) = (16 * g / size, (16 * g + 15) / size);
                let on = if from == 0 && to >= 3 { "in_".to_string() } else { format!("f_ + {from} < k1_ && f_ + {} > k0_", to + 1) };
                writeln!(fetch, "{load}{n}_{view}{b}(uint(f_){}{}, {on}, {});", if *size == w { String::new() } else { format!(" * {}u", size / w) }, if g > 0 { format!(" + {}u", g * n) } else { String::new() }, part.join(", ")).unwrap();
            }
        }
        // one of the four numbers: what a round makes, without a jump
        let t = self.reg_type(var);
        let mut own = vec![];
        for s in temps { if let KS::Set(r, _) = s { if !own.contains(r) { own.push(*r) } } }
        let mut lane = format!("{{ int g_ = f_ + @j; bool on_ = g_ >= k0_ && g_ < k1_;\n{} {} = {};\n{}", t.name(), self.reg(var), conv("g_", I, t), self.zeros(&own));
        self.quick = Some(q.iter().map(|x| (x.0, x.1)).collect());
        self.mask = Some("on_".into());
        self.masked = Some(HashSet::new());
        self.have = have;
        self.places.push(HashMap::new());
        self.loops += 1;
        for s in temps { self.plain_stmt(s); }
        self.prepare(&[what], &[]);
        let v = self.as_(what, F);
        self.loops -= 1;
        self.places.pop();
        self.have = HashMap::new();
        self.masked = None;
        self.mask = None;
        self.quick = None;
        lane.push_str(&std::mem::take(&mut self.out));
        writeln!(lane, "o_[@j] = {v}; }}").unwrap();

        writeln!(o, "bad_ = odd_; uint none_ = 0u; uint64_t none2_ = 0UL;\nint from_ = k0_ & (-{LINE}), a_ = lo_;\nwhile (true) {{").unwrap();
        for u in 0..ROOM / 4 / super::super::ptx::GROUP {
            let far = u * 4 * super::super::ptx::GROUP;
            writeln!(o, "{{ int f_ = from_ + int(me_ * 4u + {far}u); bool in_ = f_ < k1_ && f_ + 4 > k0_; float o_[4];\n{fetch}").unwrap();
            for j in 0..4 { o.push_str(&lane.replace("@j", &j.to_string())); }
            writeln!(o, "store4_(gather_, me_ * 4u + {far}u, in_, o_[0], o_[1], o_[2], o_[3]); }}").unwrap();
        }
        // everybody waits here, and hears whether somebody has seen a wrong index
        o.push_str("if (anyone_(bad_)) { fine_ = false; break; }\n");
        let (name, add) = (self.reg(sum), self.simple(op, F, &self.reg(sum), "g_"));
        writeln!(o, "int p_ = a_ - from_, z_ = min(hi_ - from_, {ROOM});\na_ += max(z_ - p_, 0);\nfor (; z_ - p_ >= 4; p_ += 4) {{ for (int u_ = 0; u_ < 4; u_ += 1) {{ float g_ = gather_[p_ + u_]; {name} = {add}; }} }}").unwrap();
        writeln!(o, "for (int u_ = 0; u_ < 3; u_ += 1) {{ bool on_ = p_ + u_ < z_; float g_ = pick_(gather_, p_ + u_, on_); float n_ = {add}; {name} = on_ ? n_ : {name}; }}\nfrom_ += {ROOM};\nif (from_ >= k1_) break;\nbarrier();\n}}\n}}\nif (fine_) {{\nif (have_) {{").unwrap();
        self.places.push(HashMap::new());
        for s in post { self.plain_stmt(s); }
        self.places.pop();
        o.push_str(&std::mem::take(&mut self.out));
        writeln!(o, "}}\n}} else if (have_) {{ it_({}); }}\n}}", first.join(", ")).unwrap();
        self.out = old;
        Some(o)
    }
}
fn at_(p: &Rc<Place>) -> usize { at(p) }
