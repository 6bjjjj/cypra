//! A few numbers that take turns: `h = state[i % 8]; ...; state[i % 8] = h` for every element i, as hashes, checksums and sums in several parts do it.
//! Round i needs what round i - 8 has left, and no other, but the C compiler does not see that through the remainder: it stores and loads the number every time.
//! Eight rounds at once have constant places in the list. Then the numbers stay in registers, and eight equal rounds side by side become operations on vectors.
//!
//! The rounds are the same ones in the same order, written several times. Only in a small body without tests: these would not become vectors.
//!
//! What the loop walks over is read for all rounds at once, in front of them. Otherwise the C compiler has to assume that a round stores what a later one reads,
//! and makes no vectors. It is right when both are the same list, so the lists are compared first.
use super::exprs::const_val;
use super::*;
use crate::ast::BinOp;

/// The most turns, and nodes of the body times turns
const MOST: i128 = 16;
const COPIES: usize = 640;

impl Gen<'_> {
    /// Writes a loop in front of the ordinary one, which has the last rounds. That one is over when the counters are not whole numbers of turns apart.
    pub(super) fn in_turns(&mut self, o: &mut String, srcs: &[LoopSrc], conds: &[String], pre: &str, steps: &[String], b: &[TS], els: &[TS]) {
        if self.opt.trace || self.f.gen || self.f.card || self.f.lane || self.f.asks || self.f.side || self.f.rolled > 0 || self.f.inner > 0 || self.f.loose.is_some() || self.f.middle.is_some() || !els.is_empty()
            || steps.len() != srcs.len() || conds.is_empty() || super::switches::off("turns") || self.c.inits.contains(&self.f.inst) { return; }
        // what is stored into a place that takes turns
        fn places<'a>(b: &'a [TS], out: &mut Vec<&'a TE>) -> bool {
            b.iter().all(|s| match &s.k {
                SX::Block(b) => places(b, out),
                SX::Set(p, _) | SX::Aug(p, ..) => {
                    if matches!(p.k, TX::Index(..)) { out.push(p); }
                    matches!(p.k, TX::Index(..) | TX::Local(_))
                }
                _ => false,
            })
        }
        let mut stores = vec![];
        if !places(b, &mut stores) { return; }
        // a variable that gets another list in a round would make the comparison of the lists in front of the loop worthless
        let other = std::cell::Cell::new(false);
        super::stmts::deep(b, &mut |_| {}, &mut |s| if let SX::Set(p, _) | SX::Aug(p, ..) = &s.k { other.set(other.get() || matches!(p.k, TX::Local(_)) && matches!(self.c.t.k(p.ty), TyK::List(_))); });
        if other.get() { return; }
        let turn = |e: &TE| {
            let TX::Index(l, at) = &e.k else { return None };
            let TyK::List(t) = self.c.t.k(l.ty) else { return None };
            let (TX::Local(_), TX::Bin(op, v, k), TyK::Int(_) | TyK::F32 | TyK::F64) = (&l.k, &at.k, self.c.t.k(self.c.t.sh(*t))) else { return None };
            let TX::Local(v) = v.k else { return None };
            let k = const_val(k)? + (*op == BinOp::And) as i128;
            let counts = srcs.iter().position(|s| s.vars.first() == Some(&v) && (s.kind == Src::Count || s.kind == Src::Range))?;
            (matches!(op, BinOp::Mod | BinOp::And) && (2..=MOST).contains(&k) && k & (k - 1) == 0).then_some((counts, k))
        };
        let Some((counts, k)) = stores.iter().find_map(|e| turn(e)) else { return };
        if !stores.iter().all(|e| turn(e) == Some((counts, k))) { return; }
        let nodes = std::cell::Cell::new(0);
        super::stmts::deep(b, &mut |_| nodes.set(nodes.get() + 1), &mut |_| {});
        if nodes.get() * k as usize > COPIES { return; }
        // every counter goes up by one, and every limit is a number
        let word = |x: &str| x.chars().all(|c| c.is_ascii_alphanumeric() || c == '_');
        let Some(at) = steps.iter().map(|s| s.strip_suffix("++").filter(|x| word(x))).collect::<Option<Vec<_>>>() else { return };
        let Some(ends) = conds.iter().map(|c| c.split_once(" < ").filter(|(i, n)| at.contains(i) && word(n))).collect::<Option<Vec<_>>>() else { return };
        let mut rounds = String::new();
        self.rounds_with(&mut rounds, "", pre, b, b, None);
        if ["cy_", "bg_", "goto ", "return"].iter().any(|x| rounds.contains(x)) { return; }
        let (n, c) = (self.id(), at[counts]);
        // elements that the rounds begin with: `x = data[i];`
        let (mut front, mut apart) = (String::new(), vec![]);
        for (j, line) in pre.lines().enumerate() {
            let Some((x, from)) = line.strip_suffix("];").and_then(|l| l.split_once(" = ")) else { continue };
            let Some((data, i)) = from.split_once('[').filter(|(d, i)| word(x) && word(d) && word(i)) else { continue };
            let (Some(k_), true) = (at.iter().position(|a| *a == i), rounds.matches(line).count() == 1) else { continue };
            let Some(end) = ends.iter().find(|e| e.0 == i).map(|e| e.1) else { continue };
            for p in &stores {
                let TX::Index(l, _) = &p.k else { return };
                let text = self.ex(l);
                let (len, to) = self.list_parts(l, &text);
                apart.push(format!("((const char*)({data} + {end}) <= (const char*)({to}) || (const char*)({to} + {len}) <= (const char*){data})"));
            }
            writeln!(front, "__typeof__(+{data}[0]) s{n}_{j}[{k}]; for (int j_ = 0; j_ < {k}; j_++) s{n}_{j}[j_] = {data}[t{n}_{k_} + j_];").unwrap();
            rounds = rounds.replacen(line, &format!("{x} = s{n}_{j}[u{n}];"), 1);
        }
        apart.sort();
        apart.dedup();
        let room: Vec<String> = ends.iter().map(|(i, e)| format!("{e} - {i} >= {k}")).collect();
        if !apart.is_empty() { writeln!(o, "const bool apart{n} = {};", apart.join(" && ")).unwrap(); }
        writeln!(o, "while ({} && !({c} & {}){}) {{", room.join(" && "), k - 1, if apart.is_empty() { String::new() } else { format!(" && apart{n}") }).unwrap();
        // (a number of the form x & ~7 tells the C compiler the last bits of every round)
        for (i, x) in at.iter().enumerate() { writeln!(o, "const i64 t{n}_{i} = {x}{};", if i == counts { format!(" & ~{}LL", k - 1) } else { String::new() }).unwrap(); }
        let all = |by: &str| at.iter().enumerate().map(|(i, x)| format!("{x} = t{n}_{i} + {by};")).collect::<Vec<_>>().join(" ");
        o.push_str(&front);
        writeln!(o, "_Pragma(\"GCC unroll {k}\")\nfor (i64 u{n} = 0; u{n} < {k}; u{n}++) {{\n{}\n{rounds}}}\n{}\n}}", all(&format!("u{n}")), all(&k.to_string())).unwrap();
    }
}
