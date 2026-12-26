//! Why a loop keeps its tests, for the programmer: `cypra check --explain` shows it. Only innermost loops whose tests stand in the way of vectors
//! are mentioned. The first reason that blocks.rs meets is the one that counts: without it there may be another one.
use super::*;
use crate::ast::BinOp;

/// How such a remark begins. driver.rs puts what follows behind the remark that wide.rs makes about the same loop.
pub const STAYS: &str = "loop: its tests stay in every round, so it does not become vectors: ";

#[derive(Default)]
pub struct Why {
    reason: std::cell::RefCell<Option<(Span, String)>>,
    /// A loop can be written several times: in versions, and in copies of its function
    said: HashSet<Span>,
}

/// CYPRA_LOOPS=off: every loop as it is written, to compare the results of a program
pub fn plain_loops() -> bool {
    std::env::var_os("CYPRA_LOOPS").is_some_and(|v| v == "off")
}

impl Gen<'_> {
    /// Remembers why a loop cannot run without its tests, if nothing else did before. Is false.
    pub fn no(&self, sp: Span, why: &str) -> bool {
        let mut r = self.why.reason.borrow_mut();
        if r.is_none() {
            *r = Some((sp, why.to_string()));
        }
        false
    }
    pub fn no_reason(&self) {
        *self.why.reason.borrow_mut() = None;
    }
    /// This statement stays as it is.
    pub fn no_stmt(&self, s: &TS) -> bool {
        self.no(s.sp, match &s.k {
            SX::Break | SX::Return(_) => "the loop can end early",
            SX::Raise(_) | SX::Try { .. } => "exceptions are raised or caught in the loop",
            SX::Expr(_) => "a call that may do anything",
            SX::Set(TE { k: TX::Index(..), .. }, _) | SX::Aug(TE { k: TX::Index(..), .. }, ..) => "an element is stored under a condition",
            SX::Set(..) | SX::Aug(..) => "the next round needs the value that this round computes",
            _ => "a statement that has no form without jumps",
        })
    }
    pub fn no_expr(&self, e: &TE) -> bool {
        self.no(e.sp, match &e.k {
            TX::Index(..) if !self.placed(e) => "this index is tested in every round: it was not clear before the loop that it always lies in the list",
            TX::Index(..) => "the place in the list does not move evenly",
            TX::Call(..) | TX::CallExtern(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallFn(..) => "a call that was not put in line",
            TX::Bin(BinOp::FloorDiv | BinOp::Mod, ..) => "a division with rounding that has no form in vectors",
            _ if !matches!(self.k(e.ty), TyK::Int(_) | TyK::Bool | TyK::F64 | TyK::F32) => "a value that is no number",
            TX::Local(_) => "a variable that other functions share",
            _ => "an operation that has no form without jumps",
        })
    }
    pub fn explains(&self) -> bool {
        self.c.explains
    }
    /// The loop `b` was written with its tests.
    pub fn loop_stays(&mut self, at: Span, b: &[TS], checks: impl Fn(&str) -> bool, plain: &str) {
        let r = self.why.reason.borrow_mut().take();
        let Some((sp, why)) = r else { return };
        let std = self.c.modules.iter().any(|m| m.is_std && m.file == at.file);
        if std || nest::has_loops(b) || !checks(plain) || !self.why.said.insert(at) {
            return;
        }
        let place = if sp.line != at.line && sp.file == at.file { format!(" (line {})", sp.line) } else { String::new() };
        self.c.remarks.push((at, format!("{STAYS}{why}{place}")));
    }
}
