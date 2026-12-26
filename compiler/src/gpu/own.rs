//! Many starts over own elements in one start of an NVIDIA card. `for k in range(10): move(ps, suns, 0.001)`: every iteration i changes only ps[i], and the next start is
//! the same loop with the same numbers and the same arrays. Then ten starts, one after the other, are one start in which every iteration makes its ten rounds: it reads its
//! elements once into registers, repeats the body there, and writes them once. For most loops of this kind the card waits for its memory, so this is nearly all of the time.
//!
//! What makes it right:
//!  - Iterations of a parallel loop never touch what another one writes (analyse.rs has shown it, for all numbers that the lists may hold). So iteration i of a round
//!    needs only what iteration i of the round before has left, and lists that nobody writes. The order "all i, then the next round" and the order "all rounds, then
//!    the next i" give the same numbers.
//!  - Every element that is written has one fixed place in an iteration, known before the body runs. Two places of a list are the same or certainly different.
//!  - When something goes wrong, every thread remembers its first round with a mistake, and the processor reports one of the lowest round: the start that would have failed
//!    first. The other rounds go on, as the other starts did, which had been given to the card before anybody could know.
//!  - Every sum and product is rounded as in the ordinary loop: see `exact`.
//! A loop in which no round needs the numbers of the one before is left alone: to repeat it would be work that nobody can see, and the card's compiler would leave it out.
//!
//! The text is the same for any number of rounds, which stands behind the other numbers from outside. A second text is for starts whose plain numbers differ, such as the
//! number of the step: it finds those of every round in a small table behind all others. std/gpuown.h decides which starts are held back and run together.
use super::analyse::{at, exposed, Analysis, Plan};
use super::kir::*;
use super::poly::{Poly, Sym};
use super::{glsl, ptx};
use crate::ast::BinOp;
use crate::diag::Span;
use std::collections::{HashMap, HashSet};
use std::rc::Rc;

/// Loops with more numbers for an iteration stay as they are: a thread has not that many registers
const NUMBERS: usize = 64;
/// With more rounds of inner loops the loop calculates, and does not wait for its own elements: there is nothing to gain. (And this text does not look at the clock, as
/// the ordinary one does when it may take long.) From 64 rounds on a thread may take two neighbours that share what they read (pair.rs), which is worth more
pub const SHORT: u32 = 1000;
pub const ALONE: u32 = 63;
/// Rounds of one start (CYCU_TOGETHER in std/gpuown.h), and numbers that may change from round to round: a program has room for 1000 numbers
const MOST: usize = 64;
const COLUMNS: usize = 8;

pub struct Own {
    /// The text, and the one for short rows when it differs; then the same for starts with other numbers, if there can be any
    pub texts: Vec<String>,
    pub varied: Vec<String>,
    /// Where these numbers stand, and whether they have two halves
    pub columns: Vec<(u32, bool)>,
    /// Lists that are written, as bits
    pub writes: u32,
    /// Bytes of an iteration that are read once and written once, instead of in every round
    pub bytes: u32,
    /// Loops in the body: the bounds of each one and of those around it. All of their rounds together must be at most `short`
    pub loops: Vec<Vec<Rounds>>,
    pub short: u32,
}
#[derive(Clone)]
pub enum Rounds {
    /// From one number to another one, which the processor knows before the loop starts
    Between(E, E),
    Most(u32),
}

/// For a text in which something can go wrong. note_() stands in front of every round and behind the last one: it keeps the first mistake of the thread, with its round
pub const NOTE: &str = "uint f_ = 0u, fn_ = 0u; int fx_ = 0, fr_ = 0, now_ = -1;
void note_() { if (f_ == 0u && e_ != 0xFFFFFFFFu) { f_ = e_; fx_ = x_; fn_ = n_; fr_ = now_; } now_ += 1; }
";
/// The end of such a text. The first start with a mistake puts its number where errors are seen (std/gpu.h), and then every round has a place of its own (cycu_own_error)
pub const NOTED: &str = "if (f_ != 0u) { uint k_ = 0x80000000u | w_[10], o_ = atomicCompSwap(err_[0], 0u, k_); if (o_ == 0u || o_ == k_) { uint s_ = 17u + uint(fr_) * 16u; if (atomicCompSwap(err_[s_], 0u, w_[9] | f_) == 0u) { err_[s_ + 1u] = uint(fx_); err_[s_ + 2u] = fn_; } } }
";

/// Elements at one place, and the registers that hold their numbers during the rounds
struct Cell {
    buf: usize,
    place: Rc<Place>,
    index: Vec<Poly>,
    dims: Vec<Poly>,
    regs: Vec<(usize, Reg)>,
}
struct Own_<'a> {
    k: &'a Kernel,
    p: &'a Plan,
    /// Variables that are set in one place only: whoever reads one finds this there (lower.rs tests variables that may have no value yet)
    defs: HashMap<Reg, E>,
    cells: Vec<Cell>,
    regs: Vec<RegInfo>,
    /// Numbers from outside that every round takes out of the table
    words: HashMap<usize, Reg>,
    /// Places with something in them that stands in a register now
    places: HashMap<usize, Rc<Place>>,
    why: Option<&'static str>,
}

pub fn off() -> bool { std::env::var("CYPRA_PTX_OWN").is_ok_and(|v| v == "off") }

/// `views`, `sites`: of the ordinary text; `shares`: neighbours share what they read (`run` in glsl.rs, pair.rs)
pub fn find(k: &Kernel, p: &Plan, views: &[usize], sites: &[(Fault, Span)], shares: bool) -> Result<Own, String> {
    if off() { return Err("switched off".into()); }
    // a thread that takes eight rows reads most numbers of the others only once, and this text would read all of them in every round
    if shares && k.axes.len() > 1 { return Err("a thread takes several rows, and that is worth more".into()); }
    if k.stage != Stage::Loop || k.opt.races || !k.sums.is_empty() || !p.atomic.is_empty() || k.bufs.len() > 32 { return Err("it adds something up, or its iterations meet".into()); }
    let mut simple = true;
    walk(&k.body, &mut |s| simple &= !matches!(s, KS::While(..) | KS::Fetch(..) | KS::Tell(..) | KS::Told(..) | KS::Tex(..) | KS::Out(..) | KS::Do(_)), &mut |_| {});
    if !simple { return Err("nobody knows how long it takes".into()); }
    // numbers that are only read stay in registers, too. When that is not certain to be right, they are read in every round
    let (mut o, all) = match one(k, p, views, sites, true, false) { Ok(o) => (o, true), Err(_) => (one(k, p, views, sites, false, false)?, false) };
    if let Ok(x) = one(k, p, views, sites, all, true) { (o.varied, o.columns) = (x.texts, x.columns); }
    if shares { o.short = ALONE; }
    Ok(o)
}

/// `all`: also what is only read stays in registers; `varied`: the text for numbers from outside that change
fn one(k: &Kernel, p: &Plan, views: &[usize], sites: &[(Fault, Span)], all: bool, varied: bool) -> Result<Own, String> {
    let mut o = Own_ { k, p, defs: HashMap::new(), cells: vec![], regs: k.regs.clone(), words: HashMap::new(), places: HashMap::new(), why: None };
    walk(&k.body, &mut |s| if let KS::Set(r, e) = s { if k.regs[*r].single { o.defs.insert(*r, e.clone()); } }, &mut |_| {});
    let loops = o.rounds(&k.body, &[])?;
    // the places of what is written, then of what is only read
    for round in 0..1 + all as usize {
        let mut found: Vec<(usize, Rc<Place>, usize)> = vec![];
        let loads = std::cell::RefCell::new(vec![]);
        walk(&k.body, &mut |s| if let KS::Store(b, x, l, _) | KS::Aug(b, x, l, ..) = s { found.push((*b, x.clone(), *l)); }, &mut |e| if let KX::Load(b, x, l) = &e.k { loads.borrow_mut().push((*b, x.clone(), *l)); });
        found.extend(loads.into_inner());
        for (b, x, l) in found {
            if p.writes[b] != (round == 0) { continue; }
            let hit = o.cell(b, &x)?;
            let Some(c) = hit else { if round == 0 { return Err(format!("the place of an element of {} is not known before the body runs", k.bufs[b].name)); } continue };
            if !o.cells[c].regs.iter().any(|r| r.0 == l) {
                if o.regs.len() - k.regs.len() >= NUMBERS { if round == 0 { return Err("an iteration has too many numbers of its own".into()); } continue; }
                let r = o.regs.len();
                o.regs.push(RegInfo { t: k.bufs[b].leaves[l].t, name: "own".into(), len: 0, single: round > 0, table: None });
                o.cells[c].regs.push((l, r));
            }
        }
    }
    let place_of = |w: usize| glsl::head(k) + k.words[..w].iter().map(|x| if x.t.size() == 8 { 2 } else { 1 }).sum::<u32>();
    let mut free: Vec<usize> = vec![];
    if varied {
        // the sizes of arrays and what the places are made of have to stay
        let fixed = std::cell::RefCell::new(HashSet::new());
        let keep = |e: &E| e.deep(&mut |x| if let KX::Word(w) = x.k { fixed.borrow_mut().insert(w); });
        k.axes.iter().for_each(|a| { keep(&a.lo); keep(&a.hi); });
        o.cells.iter().for_each(|c| c.place.index.iter().chain(&c.place.dims).for_each(keep));
        walk(&k.body, &mut |s| if let KS::Store(_, x, ..) | KS::Aug(_, x, ..) = s { x.dims.iter().for_each(keep); }, &mut |e| if let KX::Load(_, x, _) = &e.k { x.dims.iter().for_each(keep); });
        let fixed = fixed.into_inner();
        let mut seen = HashSet::new();
        walk(&k.body, &mut |_| {}, &mut |e| if let KX::Word(w) = e.k { seen.insert(w); });
        free = seen.into_iter().filter(|w| !fixed.contains(w) && (matches!(k.words[*w].t, KT::Bool | KT::F32 | INT) || matches!(k.words[*w].t, KT::Int(i) if i.bits() <= 32))).collect();
        free.sort();
        if free.is_empty() || free.len() > COLUMNS || place_of(k.words.len()) as usize + 1 + MOST * free.len() > 900 { return Err("no numbers that could change".into()); }
        for w in &free {
            o.words.insert(*w, o.regs.len());
            o.regs.push(RegInfo { t: k.words[*w].t, name: k.words[*w].name.clone(), len: 0, single: true, table: None });
        }
    }
    // the body with registers instead of memory
    let mut early = false;
    let mut body = o.block(&k.body, true, &mut early);
    if let Some(e) = o.why { return Err(e.into()); }
    let mut set: HashSet<Reg> = k.axes.iter().map(|a| a.reg).chain(o.words.values().copied()).collect();
    set.extend(o.cells.iter().filter(|c| !p.writes[c.buf]).flat_map(|c| c.regs.iter().map(|r| r.1)));
    let mut old = HashSet::new();
    exposed(&body, &mut set, &mut old, &HashSet::new());
    let written: Vec<(usize, usize, Reg)> = o.cells.iter().enumerate().filter(|c| p.writes[c.1.buf]).flat_map(|(n, c)| c.regs.iter().map(move |r| (n, r.0, r.1))).collect();
    let mut stored: HashSet<Reg> = HashSet::new();
    walk(&body, &mut |s| if let KS::Set(r, _) = s { stored.insert(*r); }, &mut |_| {});
    if !written.iter().any(|w| old.contains(&w.2) && stored.contains(&w.2)) { return Err("no round needs what the one before has left".into()); }
    // variables begin every iteration with 0, so they have to begin every round with it
    let sp = k.sp;
    let mut first = vec![];
    let mut fresh: Vec<Reg> = old.iter().copied().filter(|r| *r < k.regs.len() && k.regs[*r].table.is_none()).collect();
    fresh.sort();
    for r in fresh {
        let i = &k.regs[r];
        if i.len > 0 { return Err("a local list is read before it is filled".into()); }
        first.push(KS::Set(r, match i.t { KT::Bool => yes(false, sp), t if t.is_float() => ke(KX::Float(0.0), t, sp), t => int(0, t, sp) }));
    }
    for w in &free { first.push(KS::Set(o.words[w], ke(KX::Word(*w), k.words[*w].t, sp))); }
    first.append(&mut body);
    // read, repeat, write
    let mut out = k.clone();
    let count = o.regs.len();
    o.regs.push(RegInfo { t: I32, name: "own_rounds".into(), len: 0, single: true, table: None }); // (ptx.rs knows this name)
    out.words.push(Word { from: Source::Low, t: KT::Int(crate::types::IntK::U8), name: "rounds".into() });
    let table = place_of(k.words.len()) + 1;
    for (j, w) in free.iter().enumerate() {
        let x = format!("w_[{table}u + uint(own_rounds_{count}) * {}u + {j}u]", free.len());
        out.words[*w].from = Source::Text(match k.words[*w].t { KT::Bool => format!("({x} != 0u)"), KT::F32 => format!("uintBitsToFloat({x})"), U32 => x, _ => format!("int({x})") });
    }
    let rounds = out.words.len() - 1;
    out.words.extend((0..MOST * free.len()).map(|_| Word { from: Source::Low, t: U32, name: String::new() }));
    out.regs = o.regs;
    out.opt.f64 = true; // (whoever writes 64-bit floats into an inner loop has been told about it)
    out.opt.brief = true;
    out.body = vec![];
    let mut bytes = 0;
    for c in &o.cells {
        for (l, r) in &c.regs {
            let t = k.bufs[c.buf].leaves[*l].t;
            if p.writes[c.buf] && !early && set.contains(r) && !old.contains(r) { continue; } // every round makes a new one
            out.body.push(KS::Set(*r, ke(KX::Load(c.buf, c.place.clone(), *l), t, sp)));
            bytes += t.size();
        }
    }
    let mut after = vec![];
    for (c, l, r) in &written {
        if !stored.contains(r) { continue; }
        let c = &o.cells[*c];
        let t = k.bufs[c.buf].leaves[*l].t;
        after.push(KS::Store(c.buf, c.place.clone(), *l, ke(KX::Reg(*r), t, sp)));
        bytes += t.size();
    }
    let (before, hi) = (std::mem::take(&mut out.body), ke(KX::Word(rounds), KT::Int(crate::types::IntK::U8), sp));
    let mut text = |noted: bool| -> Result<glsl::Shader, String> {
        let note = || noted.then_some(KS::Do("note_()"));
        let round = note().into_iter().chain(first.iter().cloned()).collect();
        out.opt.noted = noted;
        out.body = before.iter().cloned().chain([KS::For { var: count, lo: int(0, I32, sp), hi: hi.clone(), step: 1, body: round }]).chain(note()).chain(after.iter().cloned()).collect();
        // the same questions as for the ordinary loop: nothing new may have to be tested, and what is read once must be there for every iteration
        let q = Analysis::new(&out, false).plan().map_err(|_| "iterations could meet".to_string())?;
        if !q.conds.iter().all(|c| p.conds.contains(c)) || !q.apart.iter().all(|c| p.apart.contains(c)) || !q.atomic.is_empty() || q.writes != p.writes { return Err("more would have to be tested before it starts".into()); }
        if !o.cells.iter().all(|c| q.free.get(&at(&c.place)).is_none_or(|v| v.iter().all(|x| *x))) { return Err("an index is not known to be right".into()); }
        glsl::write(&out, &q, true, false).map_err(|_| "it cannot be written".to_string())
    };
    let mut t = text(false)?;
    if !t.sites.is_empty() {
        t = text(true)?;
        // The places stand in the same order as in the ordinary text, so that of two mistakes in one iteration the same one is reported. That one may also have places
        // where it looks at the clock: they have numbers in between
        let (mut number, mut gone) = (String::from("f_"), 0);
        for (n, s) in sites.iter().enumerate() {
            if s.0 == Fault::Rounds { number.push_str(&format!(" + (f_ >= {}u ? 1u : 0u)", n + 1 - gone)); gone += 1; }
        }
        if !t.sites.iter().eq(sites.iter().filter(|s| s.0 != Fault::Rounds)) { return Err("it can fail in another order".into()); }
        t.text = t.text.replace("w_[9] | f_)", &format!("w_[9] | ({number}))"));
    }
    if t.team || t.collects || t.views != views { return Err("its threads work together".into()); }
    let mut texts = vec![];
    for rows in [true, false] {
        if !rows && !t.text.contains("#if ROWS") { continue; }
        texts.push(format!("// rounds: word {}\n{}", table - 1, exact(&ptx::write(&t.text, rows)?)));
    }
    if let Ok(d) = std::env::var("CYPRA_PTX_FOLDER") { let _ = std::fs::write(format!("{d}/{}_{}_own{}.txt", k.name.replace(|c: char| !c.is_alphanumeric(), "_"), k.sp.line, if varied { "_varied" } else { "" }), &t.text); }
    let writes = p.writes.iter().enumerate().fold(0, |n, (i, w)| n | (*w as u32) << i);
    let columns = free.iter().map(|w| (place_of(*w), k.words[*w].t.size() == 8)).collect();
    Ok(Own { texts, varied: vec![], columns, writes, bytes, loops, short: SHORT })
}

/// NVIDIA's compiler may make one instruction of a product and a sum, which rounds once instead of twice, wherever it finds both. In the ordinary loop it finds a product
/// that goes into memory and comes back in the next start as two numbers, here it could see both. `.rn` forbids that; what ptx.rs has put together (fma) stays. The ordinary
/// text of such a loop is written like this, too: then both do the same with every number.
pub fn exact(ptx: &str) -> String {
    ptx.replace("mul.f32 ", "mul.rn.f32 ").replace("add.f32 ", "add.rn.f32 ").replace("sub.f32 ", "sub.rn.f32 ")
}

impl Own_<'_> {
    /// The expression with only the numbers of the iteration and things from outside in it, so that it can be calculated in front of the rounds
    fn outside(&self, e: &E, depth: u32) -> Option<E> {
        if depth > 12 || !e.t.is_int() { return None; }
        Some(match &e.k {
            KX::Int(_) | KX::Word(_) | KX::Len(_) => e.clone(),
            KX::Reg(r) if self.k.axes.iter().any(|a| a.reg == *r) => e.clone(),
            KX::Reg(r) => self.outside(self.defs.get(r)?, depth + 1)?,
            KX::Num(x) => ke(KX::Num(self.outside(x, depth + 1)?), e.t, e.sp),
            KX::Bin(op @ (BinOp::Add | BinOp::Sub | BinOp::Mul), a, b) => ke(KX::Bin(*op, self.outside(a, depth + 1)?, self.outside(b, depth + 1)?), e.t, e.sp),
            _ => return None,
        })
    }
    fn form(e: &E) -> Option<Poly> {
        Some(match &e.k {
            KX::Int(v) => Poly::num(*v),
            KX::Word(w) => Poly::sym(Sym::Word(*w)),
            KX::Len(b) => Poly::sym(Sym::Len(*b)),
            KX::Reg(r) => Poly::sym(Sym::Reg(*r)),
            KX::Num(x) => Self::form(x)?,
            KX::Bin(BinOp::Add, a, b) => Self::form(a)?.plus(&Self::form(b)?, 1),
            KX::Bin(BinOp::Sub, a, b) => Self::form(a)?.plus(&Self::form(b)?, -1),
            KX::Bin(BinOp::Mul, a, b) => Self::form(a)?.times(&Self::form(b)?)?,
            _ => return None,
        })
    }
    /// The number of the cell at this place. Err: it may or may not be the same as another one of a list that is written
    fn cell(&mut self, b: usize, x: &Rc<Place>) -> Result<Option<usize>, String> {
        let all = |v: &[E]| v.iter().map(|e| self.outside(e, 0)).collect::<Option<Vec<E>>>();
        let (Some(index), Some(dims)) = (all(&x.index), all(&x.dims)) else { return Ok(None) };
        let forms = |v: &[E]| v.iter().map(Self::form).collect::<Option<Vec<Poly>>>();
        let (Some(i), Some(d)) = (forms(&index), forms(&dims)) else { return Ok(None) };
        for (n, c) in self.cells.iter().enumerate().filter(|c| c.1.buf == b) {
            if c.index == i && c.dims == d { return Ok(Some(n)); }
            let apart = c.dims == d && c.index.iter().zip(&i).any(|(p, q)| p.plus(q, -1).as_num().is_some_and(|v| v != 0));
            if self.p.writes[b] && !apart { return Err(format!("two places in {} may be the same", self.k.bufs[b].name)); }
        }
        self.cells.push(Cell { buf: b, place: Rc::new(Place { index, dims, sp: x.sp }), index: i, dims: d, regs: vec![] });
        Ok(Some(self.cells.len() - 1))
    }
    fn held(&self, b: usize, x: &Rc<Place>, l: usize) -> Option<Reg> {
        let all = |v: &[E]| v.iter().map(|e| self.outside(e, 0).and_then(|e| Self::form(&e))).collect::<Option<Vec<Poly>>>();
        let mine = self.cells.iter().any(|c| c.buf == b);
        let (i, d) = if mine { (all(&x.index)?, all(&x.dims)?) } else { return None };
        self.cells.iter().find(|c| c.buf == b && c.index == i && c.dims == d)?.regs.iter().find(|r| r.0 == l).map(|r| r.1)
    }

    /// How often the loops of the body go round
    fn rounds(&self, b: &[KS], around: &[Rounds]) -> Result<Vec<Vec<Rounds>>, String> {
        let mut out = vec![];
        for s in b {
            match s {
                KS::If(_, x, y) => for v in [x, y] { out.extend(self.rounds(v, around)?); },
                KS::For { lo, hi, step, body, .. } => {
                    let iv = |e: &E| super::analyse::range(e, &self.p.regs, false).unwrap_or((i32::MIN as i128, i32::MAX as i128));
                    let known = |e: &E| self.outside(e, 0).filter(|e| { let mut own = false; e.deep(&mut |x| own |= matches!(x.k, KX::Reg(_))); !own });
                    let me = match (super::analyse::short(iv(lo), iv(hi), *step), known(lo), known(hi)) {
                        (Some(n), ..) => Rounds::Most(n as u32),
                        (_, Some(l), Some(h)) => if *step > 0 { Rounds::Between(l, h) } else { Rounds::Between(h, l) },
                        _ => return Err("nobody knows how often its inner loop runs".into()),
                    };
                    let path: Vec<Rounds> = around.iter().cloned().chain([me]).collect();
                    out.extend(self.rounds(body, &path)?);
                    out.push(path);
                }
                _ => {}
            }
        }
        Ok(out)
    }

    /// The body of a round. `top`: outside of its loops, where the end of an iteration is the end of the round
    fn block(&mut self, b: &[KS], top: bool, early: &mut bool) -> Vec<KS> {
        b.iter().map(|s| match s {
            KS::Set(r, e) => KS::Set(*r, self.ex(e)),
            KS::SetElem(r, i, e) => KS::SetElem(*r, self.ex(i), self.ex(e)),
            KS::Store(b, x, l, e) => {
                let (r, e) = (self.held(*b, x, *l), self.ex(e));
                match r { Some(r) if e.t == self.regs[r].t => KS::Set(r, e), _ => { self.why = Some("an element gets a number of another type"); KS::Stop } }
            }
            KS::Aug(b, x, l, op, e) => {
                let (r, e) = (self.held(*b, x, *l), self.ex(e));
                match r { Some(r) => { let t = self.regs[r].t; KS::Set(r, ke(KX::Bin(*op, ke(KX::Reg(r), t, x.sp), e), t, x.sp)) } _ => { self.why = Some("an element has no register"); KS::Stop } }
            }
            KS::If(c, x, y) => KS::If(self.ex(c), self.block(x, top, early), self.block(y, top, early)),
            KS::For { var, lo, hi, step, body } => KS::For { var: *var, lo: self.ex(lo), hi: self.ex(hi), step: *step, body: self.block(body, false, early) },
            KS::Stop if top => { *early = true; KS::Continue }
            KS::Stop => { self.why = Some("an iteration ends inside of an inner loop"); KS::Stop }
            KS::Break | KS::Continue | KS::Fresh(_) => s.clone(),
            _ => { self.why = Some("it does something that cannot be repeated"); KS::Stop }
        }).collect()
    }
    fn place(&mut self, x: &Rc<Place>) -> Rc<Place> {
        if let Some(y) = self.places.get(&at(x)) { return y.clone(); }
        let index: Vec<E> = x.index.iter().map(|e| self.ex(e)).collect();
        let same = index.iter().zip(&x.index).all(|(a, b)| Rc::ptr_eq(a, b));
        let y = if same { x.clone() } else { Rc::new(Place { index, dims: x.dims.clone(), sp: x.sp }) }; // (the sizes are numbers from outside)
        self.places.insert(at(x), y.clone());
        y
    }
    fn ex(&mut self, e: &E) -> E {
        let mut two = |a: &E, b: &E| { let (x, y) = (self.ex(a), self.ex(b)); (!Rc::ptr_eq(&x, a) || !Rc::ptr_eq(&y, b)).then_some((x, y)) };
        let new = match &e.k {
            KX::Word(w) => self.words.get(w).map(|r| KX::Reg(*r)),
            KX::Int(_) | KX::Float(_) | KX::Bool(_) | KX::Reg(_) | KX::Len(_) => None,
            KX::Bin(op, a, b) => two(a, b).map(|(x, y)| KX::Bin(*op, x, y)),
            KX::Cmp(op, a, b) => two(a, b).map(|(x, y)| KX::Cmp(*op, x, y)),
            KX::And(a, b) => two(a, b).map(|(x, y)| KX::And(x, y)),
            KX::Or(a, b) => two(a, b).map(|(x, y)| KX::Or(x, y)),
            KX::Not(a) => two(a, a).map(|x| KX::Not(x.0)),
            KX::Neg(a) => two(a, a).map(|x| KX::Neg(x.0)),
            KX::Inv(a) => two(a, a).map(|x| KX::Inv(x.0)),
            KX::Num(a) => two(a, a).map(|x| KX::Num(x.0)),
            KX::Elem(r, a) => two(a, a).map(|x| KX::Elem(*r, x.0)),
            KX::Sel(c, a, b) => { let (c, a, b) = (self.ex(c), self.ex(a), self.ex(b)); Some(KX::Sel(c, a, b)) }
            KX::Fun(f, v) => { let w: Vec<E> = v.iter().map(|x| self.ex(x)).collect(); (!w.iter().zip(v).all(|(a, b)| Rc::ptr_eq(a, b))).then(|| KX::Fun(f, w)) }
            KX::Load(b, x, l) => match self.held(*b, x, *l) {
                Some(r) => Some(KX::Reg(r)),
                None => {
                    if self.p.writes[*b] { self.why = Some("an element has no register"); }
                    let y = self.place(x);
                    (!Rc::ptr_eq(&y, x)).then(|| KX::Load(*b, y, *l))
                }
            },
        };
        match new { Some(k) => ke(k, e.t, e.sp), None => e.clone() }
    }
}
