//! The language on the graphics card: `@gpu` functions, whose parallel loops become compute shaders, and `@vertex` and `@fragment` functions.
//! This runs after the types are known; cgen/card.rs writes the C code that starts the shaders. docs/gpu.md explains the design.
mod analyse;
mod fours;
mod glsl;
pub mod kir;
mod lower;
pub mod own;
mod poly;
mod ptx;
mod blocks;
mod stage;
pub mod steps;
mod tables;
mod team;

pub use analyse::Plan;
pub use glsl::{effort, Shader, HEAD};
pub use poly::{Poly, Proof, Sym};

use crate::ast::*;
use crate::check::{te, Checker};
use crate::diag::*;
use crate::tast::*;
use crate::types::UNIT;
use kir::*;

/// A loop for the card
pub struct Program {
    pub k: Kernel,
    pub plan: Plan,
    /// For numbers from outside that fit into 32 bits and indices that are known to be inside of their lists
    pub fast: Shader,
    /// For everything else
    pub careful: Shader,
    /// The same two for NVIDIA's cards (ptx.rs), then both once more for short rows, when there is a difference
    pub ptx: Vec<String>,
    /// The same two for blocks of threads with OpenGL, when the loop has loops inside that they can share (blocks.rs)
    pub blocks: Vec<Shader>,
    /// Bits for these texts: blocks for single iterations (1, 2: the careful one), blocks that collect (4)
    pub ways: u8,
    /// Places where these texts can fail: the first one, and the careful one
    pub ptx_sites: Vec<Vec<(Fault, Span)>>,
    /// Several rounds in one start, when the loop allows it (steps.rs)
    pub steps: Option<steps::Steps>,
    /// Many starts over own elements in one, when the loop allows it (own.rs)
    pub own: Option<own::Own>,
}

/// Translates the parallel loops of all `@gpu` functions.
pub fn check(c: &mut Checker) -> Res<()> {
    let mine: Vec<InstId> = (0..c.insts.len()).filter(|i| c.insts[*i].def.has_decorator("gpu")).map(|i| i as InstId).collect();
    let drawing: Vec<(InstId, Span)> = wanted(c);
    if mine.is_empty() && drawing.is_empty() {
        return Ok(());
    }
    c.fold_constants();
    let tables = tables::find(c);
    draw(c, drawing, &tables)?;
    for i in mine {
        let def = c.insts[i as usize].def.clone();
        if !def.body.as_ref().is_some_and(|b| has_loop(b)) {
            return Err(Error::new(def.span, format!("'{}' has no parallel loop for the graphics card", def.name)).hint("@gpu sends the loops written as 'parallel for i in range(n):' to the card; the rest of the function runs on the processor"));
        }
        let opt = Options { races: def.has_decorator("gpu:races"), f64: def.has_decorator("gpu:f64"), ..Options::default() };
        let mut body = std::mem::take(&mut c.insts[i as usize].body);
        let (locals, first) = (body.locals.clone(), c.kernels.len());
        let r = each_loop(&mut body.stmts, &mut |s| {
            let mut l = lower::Lower::new(c, def.name.replace("$raw", ""), s.sp, Stage::Loop, opt);
            l.tables = tables.clone();
            let k = l.parallel(i, &locals, s)?;
            let p = finish(k)?;
            if !c.modules[c.insts[i as usize].module].is_std {
                let one = (s.sp, remark(&def.name, &p));
                if !c.remarks.contains(&one) {
                    c.remarks.push(one); // (a function may be there more than once, for other types)
                }
            }
            let SX::ParFor { gpu, .. } = &mut s.k else { unreachable!("a parallel loop") };
            *gpu = Some(c.kernels.len() as u32);
            c.kernels.push(p);
            Ok(())
        });
        if r.is_ok() && c.kernels[first..].iter().any(|p| p.k.bufs.iter().any(|b| !b.array)) {
            // lists come back from the card however the function is left
            let sp = def.span;
            let back = TS { k: SX::Expr(te(TX::Op("gpu.flush", vec![]), UNIT, sp)), sp };
            let all = std::mem::take(&mut body.stmts);
            body.stmts = vec![TS { k: SX::Try { body: all, handlers: vec![], orelse: vec![], finally: vec![back] }, sp }];
        }
        c.insts[i as usize].body = body;
        r?;
    }
    Ok(())
}

/// What `cypra check --explain` says about a loop: what it needs of a card, and what makes it slower than it could be
fn remark(name: &str, p: &Program) -> String {
    let mut v = vec![];
    if p.fast.needs.long {
        v.push("it needs whole numbers with 64 bits: cards without them leave it to the processor. i32 does not, and neither does int where the range is known".to_string());
    }
    if p.fast.needs.double {
        v.push("it calculates with float (64 bits), which most cards do 16 to 64 times slower than f32".to_string());
    }
    if p.careful.text.contains("over(") {
        v.push("nobody knows how often its inner loop runs: the card gets it in small parts that are timed".to_string());
    }
    if !p.plan.conds.is_empty() {
        v.push(format!("{} tested before it starts, for example that the lists are long enough; if one fails, every index is tested instead", if p.plan.conds.len() == 1 { "one condition is".to_string() } else { format!("{} conditions are", p.plan.conds.len()) }));
    }
    let head = format!("loop of {}() for the graphics card, about {} operations for every iteration", name.replace("$raw", ""), effort(&p.k.body));
    if v.is_empty() { head } else { format!("{head}: {}", v.join("; ")) }
}
/// Functions whose text the program asks for with `gpu.glsl(f)`
fn wanted(c: &Checker) -> Vec<(InstId, Span)> {
    let mut out = vec![];
    for i in &c.insts {
        crate::cgen::walk::deep(&i.body.stmts, &mut |e| if let TX::Op("gpu.glsl", v) = &e.k {
            if let TX::Int(n) = v[0].k { out.push((n as InstId, e.sp)) }
        }, &mut |_| {});
    }
    out
}
/// Makes these texts. Functions that are used together are compared.
fn draw(c: &mut Checker, want: Vec<(InstId, Span)>, tables: &tables::Tables) -> Res<()> {
    let mut pairs: Vec<(InstId, InstId)> = vec![];
    for i in &c.insts {
        crate::cgen::walk::deep(&i.body.stmts, &mut |e| if let TX::Op("gpu.fits", v) = &e.k {
            if let (TX::Int(a), TX::Int(b)) = (&v[0].k, &v[1].k) { pairs.push((*a as InstId, *b as InstId)) }
        }, &mut |_| {});
    }
    let mut done: std::collections::HashMap<InstId, Kernel> = Default::default();
    for (i, sp) in want {
        if done.contains_key(&i) {
            continue;
        }
        let def = c.insts[i as usize].def.clone();
        let stage = if def.has_decorator("vertex") { Stage::Vertex } else { Stage::Fragment };
        let mut l = lower::Lower::new(c, def.name.clone(), def.span, stage, Options::default());
        l.tables = tables.clone();
        let k = l.whole(i).map_err(|e| e.note("the text of the shader is needed here", sp))?;
        let p = analyse::Analysis::new(&k, false).plan()?;
        let s = glsl::write(&k, &p, false, false)?;
        if std::env::var_os("CYPRA_GPU_SHOW").is_some() {
            eprintln!("---- {} at line {}\n{}", k.name, k.sp.line, s.text);
        }
        c.shaders.insert(i, s.text);
        done.insert(i, k);
    }
    for (v, f) in pairs {
        if let (Some(v), Some(f)) = (done.get(&v), done.get(&f)) {
            stage::fits(v, f)?;
        }
    }
    Ok(())
}

/// The format of a buffer that holds such structs, in the way of moderngl, and the names of the fields
pub fn vertex_layout(c: &mut Checker, t: crate::types::Ty, sp: Span) -> Res<(String, String)> {
    lower::Lower::new(c, String::new(), sp, Stage::Vertex, Options::default()).vertex_layout(t, sp)
}

/// The sizes of the dimensions of an array, as expressions of the program
pub fn array_sizes(c: &Checker, a: &TE) -> Vec<TE> {
    let x = &c.class_insts[c.class_map[&c.t.sh(a.ty)]];
    let i = x.fields.iter().position(|f| f.name == "shape").expect("the shape of an array");
    let whole = te(TX::Field(Box::new(a.clone()), i as u32, false), x.fields[i].ty, a.sp);
    let crate::types::TyK::Tuple(v) = c.t.k(whole.ty) else { return vec![] };
    (0..v.len()).map(|d| te(TX::TupleGet(Box::new(whole.clone()), d as u32), crate::types::INT, a.sp)).collect()
}

fn finish(mut k: Kernel) -> Res<Program> {
    let plan = |k: &Kernel, wide: bool| analyse::Analysis::new(k, wide).plan();
    let mut p = plan(&k, false)?;
    // inner loops that are independent, too, become further dimensions
    while let Some(m) = analyse::peel(&k) {
        match plan(&m, false) {
            Ok(q) if q.atomic.len() <= p.atomic.len() && !k.opt.races => {
                k = m;
                p = q;
            }
            _ => break,
        }
    }
    let careful = plan(&k, true).unwrap_or_else(|_| Plan { wide: true, free: Default::default(), ..p.clone() });
    let careful = Plan { atomic: p.atomic.clone(), ..careful };
    let (fast, careful_) = (glsl::write(&k, &p, false, false)?, glsl::write(&k, &careful, false, false)?);
    let mut blocks = vec![];
    if !k.spread.is_empty() {
        for q in [&p, &careful] { if let Ok(s) = glsl::write(&k, q, false, true) { if s.team { blocks.push(s); } } }
        if blocks.len() < 2 { blocks.clear(); }
    }
    let (mut ptx, mut ptx_sites, mut ways) = (vec![], vec![], 0u8);
    for rows in [true, false] {
        for (q, s) in [(&p, &fast), (&careful, &careful_)] {
            if !rows && !s.text.contains("#if ROWS") { continue; }
            let t = glsl::write(&k, q, true, false)?;
            let one = if std::ptr::eq(q, &p) { 1 } else { 2 };
            ways |= t.team as u8 * one | (t.collects as u8) << 2;
            match ptx::write(&t.text, rows) {
                Ok(mut x) => {
                    // the same with neighbours that share what they read, when that is worth it
                    if rows && !t.team {
                        let near = glsl::write(&k, q, true, true)?;
                        if near.text.contains("run_(") || near.text.contains("void both_(") {
                            if let Some(y) = ptx::write_run(&near.text, rows) { x = y; ways |= 8; }
                        }
                    }
                    if let Ok(d) = std::env::var("CYPRA_PTX_FOLDER") { let _ = std::fs::write(format!("{d}/{}_{}_{}.txt", k.name.replace(|c: char| !c.is_alphanumeric(), "_"), k.sp.line, ptx.len()), &t.text); }
                    ptx.push(x);
                    if rows { ptx_sites.push(t.sites); }
                }
                Err(e) => return Err(Error::new(k.sp, format!("this loop cannot be written for NVIDIA's cards: {e}; this is a bug in Cypra"))),
            }
        }
    }
    let own = own::find(&k, &p, &fast.views, &ptx_sites[0], ways & 8 != 0);
    if own.is_ok() { ptx.iter_mut().for_each(|x| *x = own::exact(x)); }
    if let Ok(d) = std::env::var("CYPRA_PTX_FOLDER") {
        match &own {
            Ok(s) => for (i, x) in s.texts.iter().chain(&s.varied).enumerate() { let _ = std::fs::write(format!("{d}/{}_{}_own{i}.ptx", k.name.replace(|c: char| !c.is_alphanumeric(), "_"), k.sp.line), x); },
            Err(why) => eprintln!("{} at line {}: every start for itself: {why}", k.name, k.sp.line),
        }
        for (i, x) in ptx.iter().enumerate() { let _ = std::fs::write(format!("{d}/{}_{}_{i}.ptx", k.name.replace(|c: char| !c.is_alphanumeric(), "_"), k.sp.line), x); }
    }
    let steps = steps::find(&k, &p);
    if let Ok(d) = std::env::var("CYPRA_PTX_FOLDER") {
        match &steps {
            Ok(s) => for x in &s.texts { let _ = std::fs::write(format!("{d}/{}_{}_steps{}.ptx", k.name.replace(|c: char| !c.is_alphanumeric(), "_"), k.sp.line, x.rounds), &x.ptx); },
            Err(why) => eprintln!("{} at line {}: one round in a start: {why}", k.name, k.sp.line),
        }
    }
    if std::env::var_os("CYPRA_GPU_SHOW").is_some() {
        let list = |v: &[Proof]| v.iter().map(|p| format!("  {}\n", poly::show(p))).collect::<String>();
        eprintln!("---- {} at line {}\ntested before the loop:\n{}so that iterations do not meet:\n{}{}", k.name, k.sp.line, list(&p.conds), list(&p.apart), fast.text);
        if std::env::var("CYPRA_GPU_SHOW").is_ok_and(|v| v == "2") {
            eprintln!("---- careful\n{}", careful_.text);
            for b in &blocks { eprintln!("---- blocks, {} bytes\n{}", b.room, b.text); }
        }
    }
    Ok(Program { k, plan: p, fast, careful: careful_, ptx, ptx_sites, blocks, ways, steps: steps.ok(), own: own.ok() })
}

fn has_loop(b: &[Stmt]) -> bool {
    b.iter().any(|s| {
        if matches!(&s.kind, SK::For { parallel: true, .. }) {
            return true;
        }
        let mut hit = false;
        let mut subs: Vec<&[Stmt]> = vec![];
        crate::check::syntax::each_part(s, &mut |e| hit |= has_comp(e), &mut |b| subs.push(b));
        hit || subs.into_iter().any(has_loop)
    })
}
fn has_comp(e: &Expr) -> bool {
    format!("{e:?}").contains("parallel: true")
}

/// The loops of a function that are for the card, also inside of expressions
fn each_loop(b: &mut [TS], f: &mut dyn FnMut(&mut TS) -> Res<()>) -> Res<()> {
    let mut r = Ok(());
    crate::check::constants::each_statement(b, &mut |s| {
        if r.is_ok() && matches!(s.k, SX::ParFor { gpu: Some(_), .. }) {
            r = f(s);
        }
    });
    r
}
