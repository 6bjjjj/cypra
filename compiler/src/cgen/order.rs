//! Sums of floats have to be made in the order of the program. gcc keeps a loop with such a sum out of its vectors as soon as numbers of
//! different widths take part, for example whole numbers of 32 bits that become floats: then even a division in it is done one by one. So a
//! block goes in strips of STRIP rounds. Each computes the values that will be added first, which gcc does with vectors, and then adds them
//! up, one after the other. The strips are short: while the processor adds up one of them, it computes the values of the next.
use super::{blocks::adding, *};
use crate::ast::BinOp;

const STRIP: usize = 32;
/// Around the value of such a sum in the text of a block, behind the first one the number of the statement
const OPEN: char = '\u{1}';
const CLOSE: char = '\u{2}';

/// A statement `v += x` or `v -= x` of a block
#[derive(Clone)]
pub struct Later {
    stmt: *const TS,
    var: LocalId,
    ty: Ty,
    minus: bool,
}

impl Gen<'_> {
    /// The sums that strips would help. `small`: whole numbers have 32 bits in this block. Only those that every round adds to: under a condition
    /// a jump is as fast (measured with regular and random data), because then the values that are not added cost nothing.
    pub(super) fn ordered_sums(&self, b: &[TS], small: bool) -> Vec<Later> {
        fn find(g: &Gen, b: &[TS], out: &mut Vec<Later>) -> bool {
            b.iter().all(|s| match &s.k {
                SX::Block(x) => find(g, x, out),
                _ => {
                    if let Some((var, ty, op, x)) = adding(s).filter(|a| g.c.t.is_float(a.1)) {
                        out.push(Later { stmt: s, var, ty, minus: op == BinOp::Sub });
                        return g.k(x.ty) == g.k(ty) && uses(std::slice::from_ref(s), var) == uses_in(x, var) + if matches!(s.k, SX::Set(..)) { 2 } else { 1 } && uses_in(x, var) == 0;
                    }
                    true
                }
            })
        }
        let mut out = vec![];
        if switches::off("order") || !find(self, b, &mut out) || out.is_empty() || out.len() > 4 {
            return vec![];
        }
        // nothing else in a round reads or sets the variable
        if out.iter().any(|x| uses(b, x.var) != out.iter().filter(|y| y.var == x.var).map(|y| uses(std::slice::from_ref(unsafe { &*y.stmt }), x.var)).sum::<usize>()) {
            return vec![];
        }
        // `continue` leaves out what follows
        let mut skips = false;
        stmts::deep(b, &mut |_| {}, &mut |s| skips |= matches!(s.k, SX::Continue));
        if skips {
            return vec![];
        }
        let mut widths = small;
        let single = matches!(self.k(out[0].ty), TyK::F32);
        stmts::deep(b, &mut |e| widths |= match self.k(e.ty) {
            TyK::Int(k) => k != IntK::I64 && k != IntK::U64 && (k.bits() != 32 || !single),
            TyK::F64 => single,
            TyK::F32 => !single,
            TyK::Bool => matches!(e.k, TX::Index(..)),
            _ => false,
        }, &mut |_| {});
        if widths { out } else { vec![] }
    }

    /// Is this one of them? Then only its value is written.
    pub(super) fn later(&mut self, o: &mut String, s: &TS) -> bool {
        let Some(k) = self.f.loose.as_ref().and_then(|l| l.later.iter().position(|x| std::ptr::eq(x.stmt, s))) else { return false };
        let (_, _, _, x) = adding(s).expect("a sum");
        let t = self.ex(x);
        writeln!(o, "{OPEN}{k}{t}{CLOSE}").unwrap();
        true
    }

    /// The loop of block `id` in strips. `body` is the loop with those marks, from the brace on; `int`: the type of its counter
    pub(super) fn strips(&mut self, id: u32, int: &str, steps: &str, body: &str, sums: &[Later]) -> String {
        let names: Vec<String> = sums.iter().map(|s| self.var(s.var)).collect();
        let with = |f: &dyn Fn(usize, &str) -> String| {
            let mut parts = body.split(OPEN);
            let mut o = parts.next().unwrap().to_string();
            for p in parts {
                let (x, rest) = p.split_once(CLOSE).expect("both marks");
                o.push_str(&f((x.as_bytes()[0] - b'0') as usize, &x[1..]));
                o.push_str(rest);
            }
            o
        };
        let sign = |s: &Later| if s.minus { '-' } else { '+' };
        let mut o = format!("{int} q{id} = 0;\nfor (; q{id} + {STRIP} <= ({int})n{id};) {{\n");
        for (k, s) in sums.iter().enumerate() {
            writeln!(o, "{} s{id}_{k}[{STRIP}];", self.cty(s.ty)).unwrap();
        }
        let values = with(&|k, x| format!("s{id}_{k}[r{id}] = {x};"));
        writeln!(o, "for (i32 r{id} = 0; r{id} < {STRIP}; r{id}++, q{id}++, {steps}) {{\n{}", values.strip_prefix(" {\n").expect("a brace")).unwrap();
        for (k, s) in sums.iter().enumerate() {
            if sums[..k].iter().any(|x| x.var == s.var) {
                continue;
            }
            let v = &names[k];
            write!(o, "{v} = {v}").unwrap();
            for r in 0..STRIP {
                for (j, x) in sums.iter().enumerate().filter(|x| x.1.var == s.var) {
                    write!(o, " {} s{id}_{j}[{r}]", sign(x)).unwrap();
                }
            }
            o.push_str(";\n");
        }
        let rest = with(&|k, x| format!("{0} = ({0} {1} {x});", names[k], sign(&sums[k])));
        write!(o, "}}\nfor (; q{id} < ({int})n{id}; q{id}++, {steps}){rest}").unwrap();
        o
    }
}

fn uses(b: &[TS], l: LocalId) -> usize {
    let mut n = 0;
    stmts::deep(b, &mut |e| n += matches!(e.k, TX::Local(m) if m == l) as usize, &mut |_| {});
    n
}
fn uses_in(e: &TE, l: LocalId) -> usize {
    let mut n = 0;
    stmts::each_expr(e, &mut |e| n += matches!(e.k, TX::Local(m) if m == l) as usize);
    n
}
