//! Objects that a round makes and that leave its free part. Another thread has made them, so the ordered part and lists that grow get copies. Nobody may notice
//! that, and somebody would if the object got out twice (`a.append(m); b.append(m)` puts one object into two lists), or if it changed while both parts of the
//! round have it (`d[i] = m; m.append(1)`). So:
//!
//! - ordered statements that use the same variable get one copy together,
//! - what goes into a list that grows goes nowhere else, otherwise the statements that append are ordered ones,
//! - in all other cases the variables belong to the ordered part, which then makes the object, too.
//!
//! Which variables may lead to the same object? Those that a statement of the round mentions together, and those that are connected by others, as far as their
//! types allow it.
use super::*;

/// Marks objects that the round has made, in the effects of its statements
const MINE: Bits = 1 << 60;

/// A statement or an expression of the round, in the order in which they run
struct Piece<'t> {
    at: usize,
    node: Node<'t>,
    /// An ordered statement with the variables that it gets copies of
    ordered: Option<Vec<LocalId>>,
    /// Evaluated for an ordered statement; Some(true): that one gets a copy of the result
    part: Option<bool>,
}
struct Exit {
    at: usize,
    var: Option<LocalId>,
    /// Variables that the object may come from
    of: BTreeSet<LocalId>,
    part: *const TE,
    grow: Option<usize>,
}
/// The types of changeable objects that a variable leads to; None: any
type Reach = BTreeMap<LocalId, Option<BTreeSet<Ty>>>;

fn pieces<'t>(steps: &[Step], at: &mut usize, out: &mut Vec<Piece<'t>>) {
    for x in steps {
        *at += 1;
        // SAFETY: the pointers refer into the function's body, see `stmts`
        unsafe {
            match x {
                Step::Free(s) => out.push(Piece { at: *at, node: Node::S(&**s), ordered: None, part: None }),
                Step::Ordered { s, parts, vars } => {
                    let copies = vars.iter().filter_map(|v| if let (Var::L(l), Carry::Copy) = v { Some(*l) } else { None }).collect();
                    out.push(Piece { at: *at, node: Node::S(&**s), ordered: Some(copies), part: None });
                    out.extend(parts.iter().map(|p| Piece { at: *at, node: Node::E(&*p.0), ordered: None, part: Some(p.1 == Carry::Copy) }));
                }
                Step::If { c, yes, no } => {
                    out.push(Piece { at: *at, node: Node::E(&**c), ordered: None, part: None });
                    pieces(yes, at, out);
                    pieces(no, at, out);
                }
                Step::Next => {}
            }
        }
    }
}
fn walk_piece<'t>(n: &Node<'t>, f: &mut dyn FnMut(Node<'t>)) {
    match n {
        Node::S(s) => each(std::slice::from_ref(*s), &mut vec![], &mut |n, _| f(n)),
        Node::E(e) => each_in(e, &mut vec![], &mut |n, _| f(n)),
    }
}
/// The variables that a piece mentions
fn mentions(n: &Node, types: &Reach) -> BTreeSet<LocalId> {
    let mut out = BTreeSet::new();
    walk_piece(n, &mut |n| match n {
        Node::E(TE { k: TX::Local(l) | TX::Walrus(l, _), .. }) => out.extend([*l]),
        Node::S(TS { k: SX::For(srcs, ..), .. }) => out.extend(srcs.iter().flat_map(|x| &x.vars)),
        Node::S(TS { k: SX::Try { handlers, .. }, .. }) => out.extend(handlers.iter().filter_map(|h| h.var)),
        _ => {}
    });
    out.retain(|l| types.contains_key(l));
    out
}

/// Variables that may lead to the same object
#[derive(Clone)]
struct Families(BTreeMap<LocalId, LocalId>);
impl Families {
    fn root(&self, mut l: LocalId) -> LocalId {
        while self.0[&l] != l {
            l = self.0[&l];
        }
        l
    }
    fn meet(&self, a: &BTreeSet<LocalId>, b: &BTreeSet<LocalId>) -> bool {
        a.iter().any(|x| b.iter().any(|y| self.root(*x) == self.root(*y)))
    }
}

impl Look<'_> {
    fn can_be_same(&mut self, a: &Option<BTreeSet<Ty>>, b: &Option<BTreeSet<Ty>>) -> bool {
        let (Some(a), Some(b)) = (a, b) else { return true };
        a.iter().any(|x| b.iter().any(|y| self.same(*x, *y)))
    }
    fn link(&mut self, m: BTreeSet<LocalId>, types: &Reach, fam: &mut Families) {
        let m: Vec<LocalId> = m.into_iter().collect();
        for (i, a) in m.iter().enumerate() {
            for b in &m[i + 1..] {
                if self.can_be_same(&types[a], &types[b]) {
                    let (a, b) = (fam.root(*a), fam.root(*b));
                    fam.0.insert(b, a);
                }
            }
        }
    }
    /// Connects the variables that its statements mention together
    fn links(&mut self, n: &Node, types: &Reach, fam: &mut Families) {
        if let Node::E(_) = n {
            self.link(mentions(n, types), types, fam);
        }
        let mut stmts = vec![];
        walk_piece(n, &mut |n| if let Node::S(s) = n { stmts.push(s) });
        for s in stmts {
            let mut m = BTreeSet::new();
            parts_of(s).0.into_iter().for_each(|e| m.extend(mentions(&Node::E(e), types)));
            match &s.k {
                SX::For(srcs, ..) => m.extend(srcs.iter().flat_map(|x| &x.vars).filter(|v| types.contains_key(v))),
                SX::Try { .. } => m.extend(mentions(&Node::S(s), types)), // what is raised in it gets into the variables of the handlers
                _ => {}
            }
            self.link(m, types, fam);
        }
    }
    /// May it change an object of these types, one that the round has made if it is free?
    fn changes<'t>(&mut self, cx: &mut Cx, p: &Piece<'t>, of: &Option<BTreeSet<Ty>>) -> bool {
        let (mut acts, mut out) = (vec![], Acts::default());
        match &p.node {
            Node::S(s) => self.collect(cx, std::slice::from_ref(*s), &mut acts, &mut out),
            Node::E(e) => self.collect_in(cx, e, &mut acts, &mut out),
        }
        out.wild || acts.iter().any(|a| a.write && (p.ordered.is_some() || a.bits & MINE != 0) && self.can_be_same(&Some(BTreeSet::from([a.ty])), of))
    }

    /// Looks at the split of a round. Some: the variables whose copy several ordered statements share. None: more has become ordered, split it again.
    pub(super) fn leaving<'t>(&mut self, lp: &mut Lp<'t>, steps: &[Step], grows: &[Grow], later: &mut Later<'t>) -> Option<Vec<Var>> {
        let mut types = Reach::new();
        for v in lp.sets.count.keys().copied().collect::<Vec<_>>() {
            let Var::L(l) = v else { continue };
            let ty = lp.locals[l as usize].ty;
            if !self.fx.mutable(ty) || self.old(lp, &TE { k: TX::Local(l), ty, sp: Span::default() }, 0) {
                continue;
            }
            let ts = self.fx.reach_types(ty).map(|v| v.into_iter().filter(|t| self.fx.mutable(*t)).collect());
            types.insert(l, ts);
        }
        let mut all: Vec<Piece<'t>> = vec![];
        pieces(steps, &mut 0, &mut all);

        // where objects get out
        let mut exits: Vec<Exit> = vec![];
        for p in &all {
            for l in p.ordered.iter().flatten().filter(|l| types.contains_key(l)) {
                exits.push(Exit { at: p.at, var: Some(*l), of: BTreeSet::from([*l]), part: std::ptr::null(), grow: None });
            }
            match (&p.node, p.part, p.ordered.is_some()) {
                (Node::E(e), Some(true), _) if self.fx.mutable(e.ty) => exits.push(Exit { at: p.at, var: None, of: mentions(&p.node, &types), part: *e, grow: None }),
                (n, _, false) => {
                    let mut ops = vec![];
                    walk_piece(n, &mut |n| if let Node::E(TE { k: TX::Op(_, v), .. }) = &n {
                        let Node::E(e) = n else { unreachable!() };
                        if let (Some(k), [_, x]) = (grows.iter().position(|g| g.carry == Carry::Copy && g.ops.contains(&(e as *const TE))), &v[..]) {
                            ops.push((k, x));
                        }
                    });
                    for (k, x) in ops {
                        if self.fx.mutable(x.ty) {
                            exits.push(Exit { at: p.at, var: None, of: mentions(&Node::E(x), &types), part: std::ptr::null(), grow: Some(k) });
                        }
                    }
                }
                _ => {}
            }
        }
        exits.retain(|x| !x.of.is_empty());
        if exits.is_empty() {
            return Some(vec![]);
        }

        // which variables belong together: in the free part, and in the whole round
        let mut free = Families(types.keys().map(|l| (*l, *l)).collect());
        all.iter().filter(|p| p.ordered.is_none()).for_each(|p| self.links(&p.node, &types, &mut free));
        let mut whole = free.clone();
        all.iter().filter(|p| p.ordered.is_some()).for_each(|p| self.links(&p.node, &types, &mut whole));
        let mut families: BTreeMap<LocalId, BTreeSet<LocalId>> = BTreeMap::new();
        for l in types.keys() {
            families.entry(whole.root(*l)).or_default().insert(*l);
        }

        let mut cx = lp.cx.clone();
        types.keys().for_each(|l| cx.add(*l, Origin { own: MINE, reach: MINE }));
        let (mut again, mut shared) = (false, vec![]);
        for f in families.into_values() {
            let out: Vec<&Exit> = exits.iter().filter(|x| !x.of.is_disjoint(&f)).collect();
            let Some(first) = out.iter().map(|x| x.at).min() else { continue };
            let lists: BTreeSet<usize> = out.iter().filter_map(|x| x.grow).collect();
            if !lists.is_empty() {
                // what a part has collected is copied at its end: changes in the round do not matter
                if lists.len() > 1 || out.iter().any(|x| x.grow.is_none()) {
                    lp.allowed.retain(|w| !lists.iter().any(|k| grows[*k].ops.contains(&w.0)));
                    again = true;
                }
                continue;
            }
            let names = out.iter().enumerate().any(|(i, x)| out[i + 1..].iter().any(|y| free.meet(&x.of, &y.of) && !(x.var.is_some() && x.var == y.var)));
            let after: Vec<&Piece> = all.iter().filter(|p| {
                let itself = matches!(p.node, Node::E(e) if out.iter().any(|x| std::ptr::eq(x.part, e) && x.at == first));
                p.ordered.is_none() && (p.at > first || (p.at == first && p.part.is_some())) && !itself && !mentions(&p.node, &types).is_disjoint(&f)
            }).collect();
            let several: BTreeSet<LocalId> = out.iter().enumerate().filter(|(i, x)| x.var.is_some() && out[i + 1..].iter().any(|y| x.var == y.var)).filter_map(|x| x.1.var).collect();
            let mut new = false; // such a variable gets another object in between
            for p in &after {
                walk_piece(&p.node, &mut |n| match n {
                    Node::S(TS { k: SX::Set(TE { k: TX::Local(l), .. }, _), .. }) | Node::E(TE { k: TX::Walrus(l, _), .. }) => new |= several.contains(l),
                    Node::S(TS { k: SX::For(srcs, ..), .. }) => new |= srcs.iter().flat_map(|x| &x.vars).any(|l| several.contains(l)),
                    _ => {}
                });
            }
            let mut of = Some(BTreeSet::new());
            for l in &f {
                of = match (of, &types[l]) {
                    (Some(mut a), Some(b)) => { a.extend(b); Some(a) }
                    _ => None,
                };
            }
            if names || new || (!after.is_empty() && all.iter().any(|p| (p.ordered.is_some() && p.at >= first || after.iter().any(|q| std::ptr::eq(*q, p))) && self.changes(&mut cx, p, &of))) {
                lp.both.extend(&f);
                later.vars.extend(f.into_iter().map(Var::L));
                again = true;
            } else {
                shared.extend(several.into_iter().map(Var::L));
            }
        }
        (!again).then_some(shared)
    }
}
