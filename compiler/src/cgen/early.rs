//! Fields that a row of statements reads again after it has written others: `b.vx -= dx * a.mass; b.vz -= dz * a.mass`. They are read once,
//! in front of the first write. The C compiler could do that itself, but it likes to read two neighbouring fields as one vector, and when one
//! of them was written a moment ago, the processor has to wait until that has reached the cache: the loop over the pairs of bodies in nbody
//! spent a third of its time there.
use super::*;

/// A field of the object in a variable, and the C variable that has its value
pub struct Early {
    var: LocalId,
    /// `vel.x` of `p.vel.x`, where vel is a struct
    path: Vec<u32>,
    name: String,
}

impl Gen<'_> {
    pub(super) fn block_in_order(&mut self, o: &mut String, b: &[TS]) {
        let mut k = 0;
        while k < b.len() {
            let n = b[k..].iter().take_while(|s| matches!(s.k, SX::Set(..) | SX::Aug(..)) && self.quiet(s)).count();
            if n < 2 {
                let n = n.max(1);
                b[k..k + n].iter().for_each(|s| self.stmt(o, s));
                k += n;
                continue;
            }
            let (row, before) = (&b[k..k + n], self.f.early.len());
            let first = row.iter().position(|s| self.stored(s).is_some());
            for (i, s) in row.iter().enumerate() {
                if let Some(first) = first.filter(|f| i <= *f) {
                    self.read_early(o, row, first, i);
                }
                self.stmt(o, s);
            }
            self.f.early.truncate(before);
            k += n;
        }
    }

    /// A statement that calls nothing and changes nothing but variables, elements and fields
    fn quiet(&self, s: &TS) -> bool {
        let c = self.total_changes(std::slice::from_ref(s));
        !c.unknown && !c.allocates && c.sizes.is_empty()
    }

    /// The field of an object that this statement writes
    fn stored(&self, s: &TS) -> Option<(Ty, u32)> {
        let (SX::Set(p, _) | SX::Aug(p, ..)) = &s.k else { return None };
        let mut p = p;
        while let TX::Field(b, i, _) = &p.k {
            if !self.is_struct(b.ty) {
                return Some((self.field_owner(b.ty, *i)?, *i));
            }
            p = b;
        }
        None
    }
    /// The variable with the object and the way from there, and the field of the object itself
    fn path<'a>(&self, e: &'a TE) -> Option<(LocalId, Vec<u32>, &'a TE)> {
        let TX::Field(b, i, _) = &e.k else { return None };
        match b.k {
            TX::Local(l) if !self.is_struct(b.ty) => Some((l, vec![*i], e)),
            TX::Field(..) if self.is_struct(b.ty) => {
                let (l, mut path, root) = self.path(b)?;
                path.push(*i);
                Some((l, path, root))
            }
            _ => None,
        }
    }

    /// In front of statement `at`: the fields of those objects that are known from there on. As early as possible, because gcc puts only such
    /// reads together that stand close to each other.
    fn read_early(&mut self, o: &mut String, row: &[TS], first: usize, at: usize) {
        let written = self.total_changes(row).fields;
        // variables that get another object from there on
        let mut set = HashSet::new();
        let hit = std::cell::RefCell::new(&mut set);
        stmts::deep(&row[first..], &mut |e| if let TX::Walrus(l, _) = e.k { hit.borrow_mut().insert(l); }, &mut |s| if let SX::Set(TE { k: TX::Local(l), .. }, _) | SX::Aug(TE { k: TX::Local(l), .. }, ..) = &s.k { hit.borrow_mut().insert(*l); });
        let mut found: Vec<&TE> = vec![];
        for s in &row[first + 1..] {
            let (SX::Set(p, v) | SX::Aug(p, _, v)) = &s.k else { continue };
            always_read(v, &mut found);
            if let TX::Index(b, i) = &p.k {
                always_read(b, &mut found);
                always_read(i, &mut found);
            }
        }
        let sets = |s: &TS, l: LocalId| {
            let mut hit = matches!(&s.k, SX::Set(TE { k: TX::Local(m), .. }, _) if *m == l);
            stmts::deep(std::slice::from_ref(s), &mut |e| hit |= matches!(e.k, TX::Walrus(m, _) if m == l), &mut |_| {});
            hit
        };
        for e in found {
            let Some((l, path, root)) = self.path(e) else { continue };
            let TX::Field(b, i, _) = &root.k else { continue };
            let x = &self.f.locals[l as usize];
            let plain = x.store == Store::Plain && !x.flag && !set.contains(&l) && !self.by_ref.contains(&(self.f.inst, l)) && !self.f.esc.contains(&l);
            let number = matches!(self.k(e.ty), TyK::Int(_) | TyK::F64 | TyK::F32 | TyK::Bool);
            let known = row[..first].iter().rposition(|s| sets(s, l)).map_or(0, |k| k + 1);
            if known != at || !plain || !number || self.early_field(e).is_some() || self.field_owner(b.ty, *i).is_none_or(|t| written.contains(&(t, *i))) || self.has_field(b.ty, *i) != late::Has::Always {
                continue;
            }
            let (ct, name, value) = (self.cty(e.ty), format!("f{}_{i}", self.id()), self.place(e));
            writeln!(o, "const {ct} {name} = {value};").unwrap();
            self.f.early.push(Early { var: l, path, name });
        }
    }

    /// The C variable that has the value of this field
    pub(super) fn early_field(&self, e: &TE) -> Option<String> {
        if self.f.early.is_empty() {
            return None;
        }
        let (l, path, _) = self.path(e)?;
        self.f.early.iter().find(|x| x.var == l && x.path == path).map(|x| x.name.clone())
    }
}

/// The fields that are read whenever this expression is worked out, so not those behind `and`, `or` and `if`
fn always_read<'a>(e: &'a TE, out: &mut Vec<&'a TE>) {
    match &e.k {
        TX::Bin(_, a, b) => {
            always_read(a, out);
            always_read(b, out);
        }
        TX::Num(a) | TX::Neg(a) => always_read(a, out),
        TX::Field(b, ..) => {
            out.push(e);
            always_read(b, out);
        }
        _ => {}
    }
}
