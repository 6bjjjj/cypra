//! Does it matter what a loop leaves in its variables? In
//!
//!     for k in range(8): d = x[k] - y[k]; s[k] = 1 / d
//!     for k in range(8): d = s[k] + 1; t[k] = d * d
//!
//! both loops set k and d, but nobody reads the values that the first one leaves: the second one sets them before it reads them. Then all rounds of
//! the first loop may run side by side (apart.rs), and none of them has to stay behind to set the variables.
use super::depend::open_reads;
use super::stmts::{deep, each_expr, walk};
use super::*;

impl Gen<'_> {
    /// May one of the variables `of`, which the loop body `b` sets, be read outside of it before it is set again?
    pub(super) fn left_behind(&self, b: &[TS], of: &HashSet<LocalId>) -> bool {
        let Some(whole) = self.f.body_now else { return true };
        // SAFETY: `function` and `par_for` set it for the time in which they write the body
        let whole = unsafe { &*whole };
        let mut found = false;
        self.used_outside(b, of) && (read_first(whole, b, of, &mut found) || !found)
    }
}
/// Is one of the variables read in these statements with a value that it may have had before, or got in the loop body `b`? Every list of statements is
/// asked for itself, as if nothing were set at its beginning: so it does not matter on which way the program comes there. `found`: `b` is one of the lists.
fn read_first(list: &[TS], b: &[TS], of: &HashSet<LocalId>, found: &mut bool) -> bool {
    if list.as_ptr() == b.as_ptr() && list.len() == b.len() && !b.is_empty() {
        *found = true;
        return false;
    }
    let Some(at) = list.iter().position(|s| holds(s, b)) else { return open(list, of) };
    if open(&list[..at], of) || open(&list[at + 1..], of) { return true; }
    // the statement with the loop in it: what it reads itself, and its lists of statements
    let (mut hit, mut lists): (bool, Vec<*const [TS]>) = (false, vec![]);
    walk(&list[at], &mut |e| each_expr(e, &mut |x| if let TX::Local(l) = x.k { hit |= of.contains(&l) }), &mut |x| lists.push(x));
    // SAFETY: parts of `list`
    hit || lists.into_iter().any(|x| read_first(unsafe { &*x }, b, of, found))
}
fn holds(s: &TS, b: &[TS]) -> bool {
    let mut hit = false;
    walk(s, &mut |_| {}, &mut |x| hit |= x.as_ptr() == b.as_ptr() && x.len() == b.len() || x.iter().any(|s| holds(s, b)));
    hit
}
/// Do these statements, without the loop in them, read one of the variables before they have set it?
fn open(list: &[TS], of: &HashSet<LocalId>) -> bool {
    let (mut uses, mut plain) = (false, true);
    deep(list, &mut |e| if let TX::Local(l) = e.k { uses |= of.contains(&l) }, &mut |s| plain &= !matches!(s.k, SX::Arms(_) | SX::Try { .. } | SX::ParFor { .. }));
    if !uses || !plain { return uses; }
    let mut early = HashSet::new();
    open_reads(&list.iter().collect::<Vec<_>>(), of, &mut HashSet::new(), false, &mut early);
    !early.is_empty()
}
