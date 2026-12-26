//! Code for lists whose length never changes, see `sites`: their length is a number in the code, and a list that lives inside of its object is
//! reached without loading any pointer. In memory it is an ordinary list header followed by the elements, so all other code can use it.
use super::exprs::const_val;
use super::*;

impl Gen<'_> {
    /// C type of a list with room for its n elements; its first member is the ordinary list.
    pub fn array_type(&mut self, list: Ty, n: i64) -> String {
        let TyK::List(et) = self.k(list) else { unreachable!("list type") };
        let (lt, ct) = (self.tname(list), self.cty(et));
        self.cty(list);
        let name = format!("{lt}_{n}");
        if self.arrays.insert(name.clone()) {
            writeln!(self.fwd, "typedef struct {name} {name};").unwrap();
            writeln!(self.defs, "struct {name} {{ {lt} l; {ct} e[{n}]; }};").unwrap();
        }
        name
    }
    /// Bytes of a small field; everything else counts as one word.
    fn field_bytes(&self, class: Ty, i: usize) -> usize {
        let ci = self.c.class_map[&self.c.t.sh(class)];
        let t = self.c.class_insts[ci].fields[i].ty;
        match self.c.t.k(t) {
            TyK::Int(k) => k.bits() as usize / 8,
            TyK::Bool => 1,
            TyK::F32 => 4,
            _ if self.plain_enum(t) => 4,
            _ => 8,
        }
    }
    /// The fields of a class in memory: those of the base class, plain ones, and then the lists that live inside. Plain ones leave no holes: next
    /// comes the largest one that fits without a gap, so that small ones also fill the rest of a word of the base class.
    pub fn field_order(&mut self, t: Ty) -> Vec<usize> {
        let ci = self.c.class_inst(t).expect("checked class");
        let (n, parent) = (self.c.class_insts[ci].fields.len(), self.c.class_insts[ci].parent);
        let mut order = parent.map(|p| self.field_order(p)).unwrap_or_default();
        let (inside, mut plain): (Vec<usize>, Vec<usize>) = (order.len()..n).partition(|i| self.field_inside(t, *i as u32).is_some());
        if self.class_kind(t) == Some(ClassKind::Class) {
            let place = |at: usize, bytes: usize| at.next_multiple_of(bytes) + bytes;
            let mut at = order.iter().fold(8, |at, i| place(at, self.field_bytes(t, *i)));
            while !plain.is_empty() {
                let size = |k: &usize| self.field_bytes(t, plain[*k]);
                let next = (0..plain.len()).filter(|k| at % size(k) == 0).rev().max_by_key(size).or((0..plain.len()).rev().max_by_key(size)).unwrap();
                let i = plain.remove(next);
                at = place(at, self.field_bytes(t, i));
                order.push(i);
            }
        }
        order.extend(plain);
        order.extend(inside);
        order
    }

    /// Another thread gets a copy of the bytes of an object: there the lists inside of it must point to their own elements again.
    pub fn relink(&mut self, t: Ty, tid: Tid) {
        let ci = self.c.class_inst(t).expect("checked class");
        let sets: String = (0..self.c.class_insts[ci].fields.len()).filter(|i| self.field_inside(t, *i as u32).is_some())
            .map(|i| format!("o->f{i}.l.data = o->f{i}.e; ")).collect();
        if sets.is_empty() {
            return;
        }
        let ct = self.cty(t);
        writeln!(self.helpers, "static void relink{tid}(void* copy, const void* from) {{ {ct} o = copy; (void)from; {sets}}}").unwrap();
        let row = self.rows.last_mut().expect("the row of this type");
        *row = format!("{}0, relink{tid} }}", row.strip_suffix("0, 0 }").expect("a row without functions"));
    }

    /// CYPRA_LISTS=check: the value `x` of `e`, after a test of everything that is known about this list. The program stops when it is wrong.
    pub fn verified(&mut self, e: &TE, x: String) -> String {
        let f = self.list_facts(e);
        let Some(n) = f.len else { return x };
        let (ct, t, loc) = (self.cty(e.ty), self.tmp(), self.loc(e.sp));
        let mut tests = format!("CY_LEN({t}) != {n}");
        if f.inside {
            write!(tests, " || (void*){t}->data != (void*)(({}*){t})->e", self.array_type(e.ty, n)).unwrap();
        }
        if let Some(m) = self.named_list(e) {
            write!(tests, " || (void*){t} != (void*)&{m}").unwrap();
        }
        let TyK::List(et) = self.k(e.ty) else { unreachable!("list type") };
        // tuples may have bytes between their parts
        if !matches!(self.k(et), TyK::Tuple(_)) && n > 0 {
            if let Some((k, _)) = self.constant_list(e) {
                write!(tests, " || memcmp({t}->data, {k}, sizeof {k})").unwrap();
            }
            if let (Some((k, _)), TyK::List(x)) = (self.constant_lists(e), self.k(et)) {
                let same = if matches!(self.k(x), TyK::Tuple(_)) { String::new() } else { format!(" || ({k}[i_].n && memcmp({t}->data[i_]->data, {k}[i_].p, {k}[i_].n * sizeof *{k}[i_].p))") };
                write!(tests, " || ({{ bool w_ = false; for (i64 i_ = 0; i_ < {n}; i_++) w_ = w_ || CY_LEN({t}->data[i_]) != {k}[i_].n{same}; w_; }})").unwrap();
            }
        }
        format!("({{ {ct} {t} = {x}; if ({t} && ({tests})) bg_wrong_list({loc}); {t}; }})")
    }

    /// The same for the bounds of an integer
    pub fn verified_span(&mut self, e: &TE, x: String) -> String {
        let (Some((lo, hi)), TyK::Int(k), false) = (self.span_of(e), self.k(e.ty), self.f.loose.is_some()) else {
            return x; // a block of blocks.rs may compute anything until it is tested
        };
        let (t, loc, ct) = (self.tmp(), self.loc(e.sp), k.c_name());
        let mut tests = vec![];
        if lo > k.range().0 {
            tests.push(format!("{t} < {}", self.int_lit(lo, e.ty)));
        }
        if hi < k.range().1 {
            tests.push(format!("{t} > {}", self.int_lit(hi, e.ty)));
        }
        if tests.is_empty() { x } else { format!("({{ {ct} {t} = {x}; if ({}) bg_wrong_list({loc}); {t}; }})", tests.join(" || ")) }
    }
    /// The function that tests the index `i` of element `e`; empty when no test is needed. They differ in what the exception says, as in CPython:
    /// "list index out of range", "list assignment index out of range" ...
    pub fn index_check(&self, e: &TE, i: &TE) -> &'static str {
        let bytes = matches!(&e.k, TX::Index(b, _) if matches!(self.k(b.ty), TyK::List(t) if self.c.t.sh(t) == U8));
        // the list inside of a tuple[int, ...]
        let tuple = matches!(&e.k, TX::Index(b, _) if matches!(&b.k, TX::Field(x, 0, _) if self.c.is_vartuple(x.ty).is_some()));
        match (self.is_sure(e), self.sites.check, self.nonneg(i), bytes, std::ptr::eq(self.storing, e)) {
            (true, false, ..) => "",
            (true, true, ..) => "bg_sure_index",
            (_, _, true, ..) if tuple => "cy_index_nn_tup",
            _ if tuple => "cy_index_tup",
            (_, _, true, false, false) => "cy_index_nn",
            (_, _, true, false, true) => "cy_index_nn_set",
            (_, _, true, true, false) => "cy_index_nn_u8",
            (_, _, true, true, true) => "cy_index_nn_u8set",
            (_, _, false, false, false) => "cy_index",
            (_, _, false, false, true) => "cy_index_set",
            (_, _, false, true, false) => "cy_index_u8",
            (_, _, false, true, true) => "cy_index_u8set",
        }
    }

    /// Length and data of the list `e`, whose value is the C variable `x`
    pub fn list_parts(&mut self, e: &TE, x: &str) -> (String, String) {
        if self.sites.check {
            let x = self.verified(e, x.to_string());
            return (format!("CY_LEN({x})"), format!("{x}->data"));
        }
        let f = self.list_facts(e);
        let len = f.len.map_or_else(|| format!("CY_LEN({x})"), |n| format!("{n}LL"));
        let data = match (f.inside, f.len, self.named_list(e)) {
            (true, Some(_), Some(m)) => format!("{m}.e"),
            (true, Some(n), None) => format!("(({}*){x})->e", self.array_type(e.ty, n)),
            _ => format!("{x}->data"),
        };
        (len, data)
    }
    /// The length of a list expression that needs no evaluation
    pub fn fixed_len(&mut self, e: &TE) -> Option<i64> {
        let n = self.list_facts(e).len.filter(|_| !self.sites.check)?;
        self.harmless(e).then_some(n)
    }
    /// Has the evaluation of this expression no effect, not even an exception?
    pub fn harmless(&self, e: &TE) -> bool {
        if self.eff(e) >= 2 || self.may_raise(e) {
            return false;
        }
        let mut late = false;
        stmts::each_expr(e, &mut |x| {
            if let TX::Field(b, k, _) = &x.k {
                let ci = self.c.class_map.get(&self.c.t.sh(b.ty));
                late |= ci.is_none_or(|ci| self.c.class_insts[*ci].fields[*k as usize].late) || !self.is_struct(b.ty) && self.late_somewhere(b.ty, *k);
            }
        });
        !late
    }

    /// The element `b[i]` of a list of known length
    pub fn fixed_index(&mut self, e: &TE, b: &TE, i: &TE) -> Option<String> {
        let facts = self.list_facts(b);
        let n = facts.len?;
        let loc = self.loc(e.sp);
        let check = |g: &Self, ix: &str| match const_val(i) {
            Some(k) if (0..n as i128).contains(&k) => format!("{k}"),
            Some(k) if (-(n as i128)..0).contains(&k) => format!("{}", k + n as i128),
            _ => match g.index_check(e, i) {
                "" => ix.to_string(),
                f => format!("{f}({ix}, {n}LL, {loc})"),
            },
        };
        let (x, ix) = (self.ex(b), self.ex(i));
        if self.eff(i) < 2 && self.harmless(b) {
            // a constant, or a table that is not inside of an object anyway
            if (!facts.inside || const_val(i).is_some()) && !self.sites.check {
                if let Some((name, _)) = self.constant_list(b) {
                    return Some(format!("{name}[{}]", check(self, &ix)));
                }
            }
            let (_, data) = self.list_parts(b, &x);
            return Some(format!("{data}[{}]", check(self, &ix)));
        }
        let (l, k, ct) = (self.tmp(), self.tmp(), self.cty(b.ty));
        let (_, data) = self.list_parts(b, &l);
        Some(format!("(*({{ {ct} {l} = {x}; i64 {k} = {ix}; &{data}[{}]; }}))", check(self, &k)))
    }

    /// Is this `[]` for a field whose list has its header inside of the object? It needs no memory of its own.
    pub fn empty_header(&self, class: Ty, k: u32, v: &TE) -> bool {
        matches!(&v.k, TX::List(x) if x.is_empty()) && self.field_header(class, k)
    }
    /// Such a field gets the list `v` ("" for an empty one), which nothing else knows: its header moves into the object.
    pub fn header_store(&mut self, class: Ty, k: u32, place: &str, v: &str) -> String {
        let ci = self.c.class_inst(class).expect("checked class");
        let lt = self.tname(self.c.class_insts[ci].fields[k as usize].ty);
        if v.is_empty() {
            return format!("{lt}_embed({place}, 0, 0); ");
        }
        let t = self.tmp();
        format!("{{ {lt}* {t} = {v}; *{place} = *{t}; }} ")
    }

    /// The same for an object that may have a list there already: when nobody else knew that one, a large place of its elements goes back at once.
    pub fn header_replace(&mut self, class: Ty, k: u32, place: &str, v: &str) -> String {
        if !self.field_lone(class, k) {
            return self.header_store(class, k, place, v);
        }
        let ci = self.c.class_inst(class).expect("checked class");
        let lt = self.tname(self.c.class_insts[ci].fields[k as usize].ty);
        if v.is_empty() {
            let p = self.tmp();
            return format!("{{ {lt}* {p} = {place}; {lt}_let_go({p}); {lt}_embed({p}, 0, 0); }} ");
        }
        // the place may be `pool.next().items`: it is looked for once, after the value was made
        let (t, p) = (self.tmp(), self.tmp());
        format!("{{ {lt}* {t} = {v}; {lt}* {p} = {place}; {lt}_let_go({p}); *{p} = *{t}; }} ")
    }

    // ---------------------------------------------------------------- constants

    /// A number, a text, or a tuple of them, that is known now
    pub fn is_constant(&self, e: &TE) -> bool {
        match (&e.k, const_val(e)) {
            (_, Some(v)) => match self.k(e.ty) {
                TyK::Int(k) => (k.range().0..=k.range().1).contains(&v),
                TyK::F64 | TyK::F32 => v.unsigned_abs() < 1 << 24,
                _ => false,
            },
            (TX::Float(v), _) => v.is_finite(),
            (TX::Neg(x), _) => matches!(x.k, TX::Float(v) if v.is_finite()),
            (TX::Bool(_) | TX::Str(_), _) => true,
            (TX::Tuple(v), _) => !v.is_empty() && v.iter().all(|x| self.is_constant(x)),
            // Sphere(Vec(0.0, 1.0, 2.0), 0.5): a struct, or a small class that is one inside of the compiler
            (TX::New(None, v, _), _) => !v.is_empty() && self.is_struct(e.ty) && self.c.adt(e.ty).is_some_and(|x| !self.c.changed_structs.contains(&x.0)) && v.iter().all(|x| self.is_constant(x)),
            _ => false,
        }
    }
    /// Its C text in a static table
    fn constant_text(&mut self, e: &TE) -> String {
        match (&e.k, const_val(e)) {
            (_, Some(v)) => self.int_lit(v, e.ty),
            (TX::Tuple(v) | TX::New(None, v, _), _) => format!("{{ {} }}", v.iter().map(|x| self.constant_text(x)).collect::<Vec<_>>().join(", ")),
            (TX::Neg(x), _) => format!("(-{})", self.ex(x)),
            _ => self.ex(e),
        }
    }
    /// `static T const KT..[] = { ... };` The name is made from the contents, so equal tables are one, and it is the same in every program.
    pub fn constant_array(&mut self, list: Ty, v: &[TE]) -> String {
        let TyK::List(t) = self.k(list) else { unreachable!("list type") };
        let ct = self.cty(t);
        let mut items: Vec<String> = v.iter().map(|x| self.constant_text(x)).collect();
        if items.is_empty() {
            items.push("0".into());
        }
        self.constant_data(&format!("{ct} const"), &items.join(", "))
    }
    pub fn constant_data(&mut self, ct: &str, items: &str) -> String {
        let name = format!("KT{}", units::short(&format!("{ct} {items}")));
        if self.arrays.insert(name.clone()) {
            writeln!(self.data, "static {ct} {name}[] = {{ {items} }};").unwrap();
        }
        name
    }

    /// `for x in list` over constants needs no list at all. Returns the C expressions for its length and data.
    pub fn constant_source(&mut self, o: &mut String, e: &TE) -> Option<(String, String)> {
        if self.sites.check {
            return None;
        }
        if let TX::Bytes(b) = &e.k {
            if b.is_empty() || b.len() > 4096 {
                return None;
            }
            let text = b.iter().map(|x| x.to_string()).collect::<Vec<_>>().join(", ");
            return Some((format!("{}LL", b.len()), self.constant_data("u8 const", &text)));
        }
        if let TX::List(v) = &e.k {
            // written right there
            if v.is_empty() || v.len() > 4096 || !v.iter().all(|x| self.is_constant(x)) {
                return None;
            }
            let name = self.constant_array(e.ty, v);
            return Some((format!("{}LL", v.len()), name));
        }
        if let (TX::Index(b, i), true) = (&e.k, matches!(self.k(e.ty), TyK::List(_))) {
            if self.harmless(b) {
                if let Some((name, n)) = self.constant_lists(b) {
                    let (ix, loc) = (self.ex(i), self.loc(e.sp));
                    let ix = match self.index_check(e, i) {
                        "" => ix,
                        f => format!("{f}({ix}, {n}LL, {loc})"),
                    };
                    let k = self.hidden(o, "i64", None, &ix);
                    let TyK::List(t) = self.k(e.ty) else { unreachable!() };
                    let ct = self.cty(t);
                    let len = self.hidden(o, "i64", None, &format!("{name}[{k}].n"));
                    let data = self.hidden(o, &format!("{ct} const*"), None, &format!("{name}[{k}].p"));
                    return Some((len, data));
                }
            }
        }
        if !self.harmless(e) {
            return None;
        }
        let (name, n) = self.constant_list(e)?;
        Some((format!("{n}LL"), name))
    }

    // ---------------------------------------------------------------- new lists that are not on the heap

    /// `self.name = [...]` in a constructor, for a list that lives inside of the object
    pub fn build_inside(&mut self, o: &mut String, p: &TE, v: &TE, n: i64) {
        let (at, d) = (self.array_type(p.ty, n), self.tmp());
        let place = self.place(p);
        writeln!(o, "{{ {at}* {d} = ({at}*){place};").unwrap();
        self.verify_new(o, &d, v);
        self.build_at(o, &d, v, p.ty, n, true);
        o.push_str("}\n");
    }
    /// The same for a list in static memory or on the stack, as an expression
    pub fn build_home(&mut self, v: &TE, name: &str, frame: bool, n: i64) -> String {
        let (at, d) = (self.array_type(v.ty, n), self.tmp());
        if frame {
            let line = format!("  {at} {name}{};\n", if self.sites.check { " __attribute__((cleanup(bg_wipe_list)))" } else { "" });
            if !self.f.memory.contains(&line) {
                self.f.memory += &line;
            }
        } else if self.arrays.insert(name.to_string()) {
            writeln!(self.data, "static {at} {name};").unwrap();
        }
        let mut o = format!("({{ {at}* const {d} = &{name};\n");
        if !frame {
            self.verify_new(&mut o, &d, v);
        }
        self.build_at(&mut o, &d, v, v.ty, n, !frame);
        o + &format!("&{d}->l; }})")
    }
    /// CYPRA_LISTS=check: only one list may ever live in static memory or in a field
    fn verify_new(&mut self, o: &mut String, d: &str, v: &TE) {
        if self.sites.check {
            let loc = self.loc(v.sp);
            writeln!(o, "if ({d}->l.h.tid) bg_wrong_list({loc});").unwrap();
        }
    }
    /// Fills the memory of a list that starts to live: `new` memory is zero, other memory may hold the last list that lived there, which
    /// the new elements may be made from.
    fn build_at(&mut self, o: &mut String, d: &str, v: &TE, list: Ty, n: i64, new: bool) {
        let TyK::List(et) = self.k(list) else { unreachable!("list type") };
        let (lt, ct) = (self.tname(list), self.cty(et));
        match &v.k {
            TX::List(items) if items.iter().all(|x| self.is_constant(x)) => {
                let name = self.constant_array(list, items);
                writeln!(o, "memcpy((void*){d}->e, {name}, sizeof {d}->e);").unwrap();
            }
            TX::List(items) => {
                let mut sets = String::new();
                for (k, x) in items.iter().enumerate() {
                    let x = self.ex(x);
                    if new {
                        writeln!(o, "{d}->e[{k}] = {x};").unwrap();
                    } else {
                        let t = self.tmp();
                        writeln!(o, "{ct} {t} = {x};").unwrap();
                        write!(sets, "{d}->e[{k}] = {t}; ").unwrap();
                    }
                }
                writeln!(o, "{sets}").unwrap();
            }
            TX::Op("repeat", a) if matches!(&a[0].k, TX::List(x) if x.len() == 1) => {
                let TX::List(items) = &a[0].k else { unreachable!() };
                let x = self.ex(&items[0]);
                if new {
                    writeln!(o, "{lt}_fill({d}->e, {x}, {n});").unwrap();
                } else {
                    let t = self.tmp();
                    writeln!(o, "{ct} {t} = {x}; for (i64 i_ = 0; i_ < {n}; i_++) {d}->e[i_] = {t};").unwrap();
                }
            }
            TX::Op("list.zeroed", _) if new => {}
            TX::Op("list.zeroed", _) => writeln!(o, "memset((void*){d}->e, 0, sizeof {d}->e);").unwrap(),
            _ => {
                let (x, s) = (self.ex_value(v), self.tmp());
                writeln!(o, "{lt}* {s} = {x}; memcpy((void*){d}->e, {s}->data, sizeof {d}->e);").unwrap();
            }
        }
        writeln!(o, "{lt}_embed(&{d}->l, {d}->e, {n});").unwrap();
    }
}
