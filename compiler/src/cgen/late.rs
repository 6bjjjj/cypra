//! Late fields (see check/late.rs). An object knows whether it has such a field by a flag next to the value, or, when the value is a
//! pointer that cannot be None, by the pointer not being null. A late field that no statement stores takes no room: no object has it.
use super::*;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Has {
    /// Every object has the field.
    Always,
    NonNull,
    Flag,
    Never,
}

/// The class that declares field `i` of class type `t` and the field's place, the same for all classes that share it.
fn decl(c: &mut Checker, t: Ty, i: u32) -> Option<(u32, u32)> {
    let mut d = t;
    loop {
        let ci = c.class_inst(d).ok()?;
        let Some(p) = c.class_insts[ci].parent else { break };
        let pi = c.class_inst(p).ok()?;
        if i as usize >= c.class_insts[pi].fields.len() {
            break;
        }
        d = p;
    }
    c.adt(d).map(|(k, _)| (k, i))
}

impl Gen<'_> {
    /// Finds the fields that are late in some class and those that some statement of the program stores.
    pub fn late_tables(&mut self) {
        if self.c.late.tables.is_some() {
            return;
        }
        let mut late = HashSet::new();
        for ci in 0..self.c.class_insts.len() {
            let t = self.c.class_insts[ci].ty;
            if self.c.t.open_var(t).is_some() || self.class_kind(t) != Some(ClassKind::Class) {
                continue;
            }
            for i in 0..self.c.class_insts[ci].fields.len() {
                if self.c.class_insts[ci].fields[i].late {
                    late.extend(decl(self.c, t, i as u32));
                }
            }
        }
        let (mut stored, mut sets): (Vec<(Ty, u32)>, Vec<(Ty, u32)>) = (vec![], vec![]);
        if !late.is_empty() {
            for k in 0..self.c.insts.len() {
                walk::deep(&self.c.insts[k].body.stmts, &mut |e| match &e.k {
                    TX::New(None, v, _) => stored.extend(v.iter().enumerate().filter(|x| !matches!(x.1.k, TX::Op("unset", _))).map(|x| (e.ty, x.0 as u32))),
                    TX::New(Some(_), _, d) => stored.extend(d.iter().map(|x| (e.ty, x.0))),
                    _ => {}
                }, &mut |s| {
                    if let SX::Set(TE { k: TX::Field(b, i, _), .. }, _) = &s.k {
                        sets.push((b.ty, *i));
                    }
                });
            }
        }
        stored.extend(sets);
        let mut live = HashSet::new();
        for (t, i) in stored {
            if self.c.adt(t).is_some() {
                live.extend(decl(self.c, t, i));
            }
        }
        self.c.late.tables = Some((late, live));
    }

    /// Is field `i` of class type `t` late in some class? For code that may not change the generator's state: when it cannot tell, yes.
    pub fn late_somewhere(&self, t: Ty, i: u32) -> bool {
        let Some((late, _)) = &self.c.late.tables else { return true };
        if late.is_empty() {
            return false;
        }
        let mut d = self.c.t.sh(t);
        loop {
            let Some(&ci) = self.c.class_map.get(&d) else { return true };
            let Some(p) = self.c.class_insts[ci].parent else { break };
            let p = self.c.t.sh(p);
            let Some(&pi) = self.c.class_map.get(&p) else { return true };
            if i as usize >= self.c.class_insts[pi].fields.len() {
                break;
            }
            d = p;
        }
        self.c.adt(d).is_none_or(|(k, _)| late.contains(&(k, i)))
    }

    /// How objects of class type `t` know whether they have field `i`.
    pub fn has_field(&mut self, t: Ty, i: u32) -> Has {
        let ci = self.c.class_inst(t).expect("checked class");
        let f = self.c.class_insts[ci].fields[i as usize].clone();
        let non_null = self.never_zero(f.ty);
        if self.is_struct(t) {
            return if f.late && non_null { Has::NonNull } else { Has::Always };
        }
        self.late_tables();
        let key = decl(self.c, t, i);
        let (late, live) = self.c.late.tables.as_ref().unwrap();
        match key {
            Some(k) if late.contains(&k) => {
                if !live.contains(&k) {
                    Has::Never
                } else if non_null {
                    Has::NonNull
                } else {
                    Has::Flag
                }
            }
            _ => Has::Always,
        }
    }

    /// Member declarations of field `i` of a class: none for a field that no object has.
    pub fn field_members(&mut self, t: Ty, i: u32, ct: &str) -> String {
        match self.has_field(t, i) {
            Has::Never => String::new(),
            Has::Flag => format!("{ct} f{i}; u8 s{i}; "),
            _ => format!("{ct} f{i}; "),
        }
    }

    /// The flag of field `i` of the object `ptr`.
    fn flag_of(&mut self, t: Ty, i: u32, ptr: &str) -> String {
        let f = self.field_of(t, i, ptr);
        format!("{}s{i}", f.strip_suffix(&format!("f{i}")).unwrap())
    }

    /// A test that object `ptr` has field `i`.
    pub fn has_text(&mut self, t: Ty, i: u32, ptr: &str) -> String {
        match self.has_field(t, i) {
            Has::Always => "1".into(),
            Has::Never => "0".into(),
            Has::NonNull => {
                let ft = self.c.class_inst(t).map(|ci| self.c.class_insts[ci].fields[i as usize].ty).expect("checked class");
                let f = self.field_of(t, i, ptr);
                self.there(ft, &f)
            }
            Has::Flag => self.flag_of(t, i, ptr),
        }
    }

    /// Raises AttributeError for field `name` (a C string) of the object `o` of class `t`.
    fn no_attr(&mut self, t: Ty, o: &str, name: &str, loc: &str) -> String {
        format!("cy_fail_attr({}, {name}, {loc})", self.class_name(t, o))
    }
    /// The name of the class of object `o`, as a C string
    pub fn class_name(&mut self, t: Ty, o: &str) -> String {
        if self.bare_class(t) { c_str(&self.c.t.show(t)) } else { format!("cy_types[((CyObj*){o})->tid].name") }
    }

    /// `obj.x` of a late field as a C lvalue that raises AttributeError when the object lacks the field.
    pub fn late_place(&mut self, e: &TE, h: Has) -> String {
        let TX::Field(b, i, _) = &e.k else { unreachable!() };
        let (ct, ft) = (self.cty(b.ty), self.cty(e.ty));
        let (x, o, loc) = (self.ex(b), self.tmp(), self.loc(e.sp));
        let ci = self.c.class_inst(b.ty).expect("checked class");
        let name = c_str(&self.c.class_insts[ci].fields[*i as usize].name);
        let fail = self.no_attr(b.ty, &o, &name, &loc);
        if h == Has::Never {
            return format!("(*({{ {ct} {o} = {x}; {fail}; ({ft}*)0; }}))");
        }
        let (f, has) = (self.field_of(b.ty, *i, &o), self.has_text(b.ty, *i, &o));
        format!("(*({{ {ct} {o} = {x}; if (CY_UNLIKELY(!{has})) {fail}; &{f}; }}))")
    }

    /// Stores `v` in field `i` of the new object `ptr`; `set`: the object has the field from now on.
    pub fn field_store(&mut self, t: Ty, i: u32, ptr: &str, v: &str, set: bool) -> String {
        let f = self.field_of(t, i, ptr);
        if self.field_header(t, i) {
            return self.header_store(t, i, &f, v);
        }
        if set && self.has_field(t, i) == Has::Flag {
            let s = self.flag_of(t, i, ptr);
            return format!("{f} = {v}; {s} = 1; ");
        }
        format!("{f} = {v}; ")
    }

    /// `obj.x = v` of a late field: value first, then the object, as in Python.
    pub fn late_set(&mut self, o: &mut String, p: &TE, v: &TE) -> bool {
        let TX::Field(b, i, _) = &p.k else { return false };
        if self.is_struct(b.ty) {
            return false;
        }
        let h = self.has_field(b.ty, *i);
        if !matches!(h, Has::Flag | Has::NonNull) {
            return false;
        }
        let (ct, vt) = (self.cty(b.ty), self.cty(p.ty));
        let (x, bx, t) = (self.ex(v), self.ex(b), self.tmp());
        let f = self.field_of(b.ty, *i, &format!("o{t}"));
        let s = if h == Has::Flag { format!(" {} = 1;", self.flag_of(b.ty, *i, &format!("o{t}"))) } else { String::new() };
        writeln!(o, "{{ {vt} {t} = {x}; {ct} o{t} = {bx}; {f} = {t};{s} }}").unwrap();
        true
    }

    /// `hasattr(obj, "x")` and `del obj.x` of a field.
    pub fn late_op(&mut self, n: &str, e: &TE) -> String {
        let TX::Field(b, i, _) = &e.k else { unreachable!() };
        let (ct, x, o) = (self.cty(b.ty), self.ex(b), self.tmp());
        let has = self.has_text(b.ty, *i, &o);
        if n == "field.has" {
            return format!("({{ {ct} {o} = {x}; (bool){has}; }})");
        }
        let ci = self.c.class_inst(b.ty).expect("checked class");
        let name = c_str(&self.c.class_insts[ci].fields[*i as usize].name);
        let loc = self.loc(e.sp);
        let clear = match self.has_field(b.ty, *i) {
            Has::Flag => {
                let (f, s) = (self.field_of(b.ty, *i, &o), self.flag_of(b.ty, *i, &o));
                format!("{s} = 0; memset(&{f}, 0, sizeof {f});")
            }
            Has::NonNull => {
                let f = self.field_of(b.ty, *i, &o);
                format!("memset(&{f}, 0, sizeof {f});")
            }
            _ => String::new(),
        };
        let fail = self.no_attr(b.ty, &o, &name, &loc);
        format!("({{ {ct} {o} = {x}; if (CY_UNLIKELY(!{has})) {fail}; {clear} }})")
    }
}
