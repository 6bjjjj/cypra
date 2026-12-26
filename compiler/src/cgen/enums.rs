//! How enums are stored, and which objects need no header.
//!
//! * An enum without any payload is a number.
//! * An enum that does not contain itself and is small is a value, like a struct (`Layout`). The pointers of its variants lie on top of each
//!   other in places of their own, where the collector always finds null or an object. The numbers are packed into words, which the variants
//!   share as well: words live in registers, unlike a C union. Tag 0 stands for None, so `E?` needs no more room than `E`.
//! * Every other enum is a reference. Objects are aligned to 16 bytes, so that the reference itself has room for the number of the variant,
//!   and a variant without payload needs no object at all. When there are more than 16 variants, 15 says that the object has a type id.
//!   In programs with threads every object has one, and the references are plain addresses.
//!
//! An object whose type follows from the reference (a variant, or a class without base class, traits and subclasses) has no header when that
//! makes its slot smaller: `Add(l: Expr, r: Expr)` takes 16 bytes instead of 32. The collector asks the block of such an object for its type.
//! Objects without pointers never have one: then the collector marks them without looking at them.
//!
//! Everything about the layout of a value is in `parts`, `place`, `split_value`, `join_value`, `value_members`, `value_ptrs` and `c_size`.
//! Texts are members `CyS s0` of their own. The collector follows the first word of a text only when the second one says so: a variant with
//! fewer texts keeps numbers in the first words of the others, whose second word is 0 then. No pointer may be there.
use super::late::Has;
use super::*;
use std::rc::Rc;

/// Words of the largest enum that is a value. Measured with 2 to 10 words: lists of values are faster at every size (0.7 to 0.8 of the time),
/// but where they are copied a lot, as in growing dictionaries and in sorting, 8 words are no gain any more. Lists of enums whose large
/// variant is rare take two to three times the memory of references.
const MOST_WORDS: u32 = 6;
/// Types without object headers: CY_NBARE of cypra.h
const MOST_BARE: u32 = 64;
/// References have room for this many variants. If an enum has more, the last number stands for all others.
const MOST_TAGS: u32 = 16;

#[derive(Clone)]
pub enum Repr {
    /// The number of the variant
    Plain,
    Value(Rc<Layout>),
    /// A reference with the variant in its low four bits, see `low_bits`
    Tagged,
    /// A reference to an object that begins with its type id
    Object,
}

/// Where a scalar part of a payload is
#[derive(Clone, Copy, Debug, PartialEq)]
enum Slot {
    /// Pointer p0, p1, ...
    Ptr(u32),
    /// Word and first bit. Words beyond `Layout::words` are in texts, see `Layout::word`.
    Bits(u32, u32),
    /// Text s0, s1, ...
    Text(u32),
}
/// struct { char* p0; ...; u64 w0; ...; CyS s0; ... }
#[derive(Debug)]
pub struct Layout {
    ptrs: u32,
    words: u32,
    texts: u32,
    /// The tag is in the low three bits of p0, otherwise in the lowest byte of w0.
    low: bool,
    /// Variant, payload, scalar parts of the payload
    slots: Vec<Vec<Vec<Slot>>>,
}

impl Layout {
    /// Size in words
    fn size(&self) -> u32 {
        self.ptrs + self.words + 2 * self.texts
    }
    /// The member that is word `w`. A variant uses the first texts for its texts and the last ones for numbers.
    fn word(&self, w: u32) -> String {
        if w < self.words { format!("w{w}") } else { format!("s{}.a", self.texts - 1 - (w - self.words)) }
    }
}

/// A scalar part of a value
#[derive(Clone, Copy, PartialEq)]
enum Part {
    /// For the collector; true: the three low bits are always 0
    Ptr(bool),
    /// Number of 8, 16, 32 or 64 bits
    Num(u32),
    /// CyS
    Text,
}

/// Gives every part of every variant its place.
fn place(all: &[Vec<Vec<Part>>], low: bool) -> Layout {
    let count = |v: &[Vec<Part>]| v.iter().flatten().filter(|p| **p == Part::Text).count() as u32;
    let texts = all.iter().map(|v| count(v)).max().unwrap_or(0);
    let (mut ptrs, mut words, mut slots) = (low as u32, !low as u32, vec![]);
    for v in all {
        let parts: Vec<Part> = v.iter().flatten().copied().collect();
        let mut at = vec![Slot::Ptr(0); parts.len()];
        // the first pointer has the tag in its low bits
        let mut order: Vec<usize> = (0..parts.len()).filter(|i| matches!(parts[*i], Part::Ptr(_))).collect();
        order.sort_by_key(|i| low && parts[*i] != Part::Ptr(true));
        let first = (low && order.first().is_some_and(|i| parts[*i] != Part::Ptr(true))) as u32;
        for (k, i) in order.iter().enumerate() {
            at[*i] = Slot::Ptr(first + k as u32);
        }
        ptrs = ptrs.max(if order.is_empty() { 0 } else { first + order.len() as u32 });
        // large numbers first: then no bits are lost
        let mut used: Vec<u64> = if low { vec![] } else { vec![0xFF] };
        for bits in [64, 32, 16, 8] {
            for i in (0..parts.len()).filter(|i| parts[*i] == Part::Num(bits)) {
                let mask = |s: u32| (u64::MAX >> (64 - bits)) << s;
                let free = |w: u64| (0..64 / bits).map(|k| k * bits).find(|s| w & mask(*s) == 0);
                let w = used.iter().position(|w| free(*w).is_some()).unwrap_or(used.len());
                if w == used.len() {
                    used.push(0);
                }
                let s = free(used[w]).unwrap();
                used[w] |= mask(s);
                at[i] = Slot::Bits(w as u32, s);
            }
        }
        // what does not fit into the words goes into texts that this variant does not have
        words = words.max((used.len() as u32).saturating_sub(texts - count(v)));
        (0..parts.len()).filter(|i| parts[*i] == Part::Text).enumerate().for_each(|(k, i)| at[i] = Slot::Text(k as u32));
        let mut rest = at.into_iter();
        slots.push(v.iter().map(|f| rest.by_ref().take(f.len()).collect()).collect());
    }
    Layout { ptrs, words, texts, low, slots }
}

/// Size of a C struct with members of these sizes and alignments, in this order
fn struct_size(members: &[(i64, i64)]) -> (i64, i64) {
    let (mut at, mut most) = (0, 1);
    for (size, align) in members {
        at = (at + align - 1) / align * align + size;
        most = most.max(*align);
    }
    if at == 0 { (1, 1) } else { ((at + most - 1) / most * most, most) }
}

impl Gen<'_> {
    // ---------------------------------------------------------------- choice

    /// Chooses the representation of every enum of the program. Types that turn up later are references.
    pub fn find_reprs(&mut self) {
        let (mut n, mut all, known) = (0, vec![], self.c.class_insts.len());
        while n < self.c.t.len() {
            let t = Ty(n as u32);
            n += 1;
            let TyK::Adt(c, _) = *self.c.t.k(t) else { continue };
            // the payloads of an enum may name further types; a type that contains ever larger ones has no end
            if self.c.t.sh(t) == t && self.c.class_def(c).kind == ClassKind::Enum && self.c.t.open_var(t).is_none() && self.c.class_insts.len() < known + 4096 && self.c.class_inst(t).is_ok() {
                all.push(t);
            }
        }
        for t in all {
            self.choose(t);
        }
        self.find_hashed();
    }
    fn choose(&mut self, t: Ty) -> Repr {
        let t = self.c.t.sh(t);
        if let Some(r) = self.reprs.get(&t) {
            return r.clone();
        }
        let same = self.c.t.resolve(t); // written without type variables
        if same != t {
            let r = self.choose(same);
            self.reprs.insert(t, r.clone());
            return r;
        }
        let r = match self.reference(t) {
            r @ Repr::Plain => r,
            r => match if self.holds_itself(t) { None } else { self.layout(t) } {
                Some(l) => Repr::Value(Rc::new(l)),
                None => r,
            },
        };
        self.reprs.insert(t, r.clone());
        r
    }
    /// Do threads get copies of such objects from one another?
    fn travels(&self, t: Ty) -> bool {
        self.c.uses_threads || self.carried.contains(&self.c.t.sh(t))
    }
    /// The representation of an enum that is not a value
    fn reference(&self, t: Ty) -> Repr {
        let (c, _) = self.c.adt(t).expect("enum type");
        let v = &self.c.class_def(c).variants;
        if v.iter().all(|v| v.fields.is_empty()) {
            Repr::Plain
        } else if self.travels(t) {
            Repr::Object
        } else {
            Repr::Tagged
        }
    }
    pub fn repr(&self, t: Ty) -> Repr {
        self.reprs.get(&self.c.t.sh(t)).cloned().unwrap_or_else(|| self.reference(t))
    }
    fn layout_of(&self, t: Ty) -> Option<Rc<Layout>> {
        match self.reprs.get(&self.c.t.sh(t)) {
            Some(Repr::Value(l)) => Some(l.clone()),
            _ => None,
        }
    }
    /// Is this an enum that is stored like a struct? 0 is no value of it.
    pub fn value_enum(&self, t: Ty) -> bool {
        self.layout_of(t).is_some()
    }
    pub fn value_bytes(&self, t: Ty) -> i64 {
        self.layout_of(t).map_or(8, |l| l.size() as i64 * 8)
    }

    /// Can a value of an enum contain another one of the same type, not counting what is behind a pointer?
    fn holds_itself(&self, t: Ty) -> bool {
        let of = |t: Ty| self.c.adt(t).map(|x| x.0);
        let (mut seen, mut todo, mut again) = (HashSet::new(), vec![t], 0);
        while let Some(x) = todo.pop() {
            let inst = || self.c.class_map.get(&self.c.t.sh(x)).map(|i| &self.c.class_insts[*i]);
            let parts: Vec<Ty> = match self.c.t.k(x) {
                TyK::Tuple(v) => v.clone(),
                TyK::Opt(x) => vec![*x],
                TyK::Adt(..) => match (self.class_kind(x), inst()) {
                    (Some(ClassKind::Struct), Some(i)) => i.fields.iter().map(|f| f.ty).collect(),
                    (Some(ClassKind::Enum), Some(i)) => i.variants.iter().flat_map(|v| v.1.iter().map(|f| f.1)).collect(),
                    (Some(ClassKind::Struct | ClassKind::Enum), None) => return true, // not known
                    _ => vec![],
                },
                _ => vec![],
            };
            for p in parts {
                let p = self.c.t.sh(p);
                // Tree[T] may contain a Tree[list[T]], and so on
                again += (of(p).is_some() && of(p) == of(t)) as u32;
                if p == t || again > 3 {
                    return true;
                }
                if seen.insert(p) {
                    todo.push(p);
                }
            }
        }
        false
    }

    fn layout(&mut self, t: Ty) -> Option<Layout> {
        let ci = self.c.class_inst(t).ok()?;
        let vars = self.c.class_insts[ci].variants.clone();
        let mut all = vec![];
        for (_, fs) in &vars {
            let mut v = vec![];
            for (_, ft) in fs {
                let mut p = vec![];
                if !self.parts(*ft, &mut p) || p.len() > 4 * MOST_WORDS as usize {
                    return None;
                }
                v.push(p);
            }
            all.push(v);
        }
        if all.len() > 250 {
            return None;
        }
        let mut l = place(&all, false);
        // Other threads get copies of objects, where every pointer is one to the start of an object.
        if all.len() < 8 && !self.travels(t) {
            let low = place(&all, true);
            if low.size() < l.size() {
                l = low;
            }
        }
        (l.size() <= MOST_WORDS).then_some(l)
    }

    /// The scalar parts of a value, in the order of `split_value` and `join_value`; false for types that have none.
    fn parts(&mut self, t: Ty, out: &mut Vec<Part>) -> bool {
        let t = self.c.t.sh(t);
        match self.k(t) {
            TyK::Int(k) => out.push(Part::Num(k.bits())),
            TyK::Bool => out.push(Part::Num(8)),
            TyK::F32 => out.push(Part::Num(32)),
            TyK::F64 | TyK::Ptr | TyK::CStr => out.push(Part::Num(64)),
            TyK::Str => out.push(Part::Text),
            TyK::Unit | TyK::Never | TyK::Var(_) => return false,
            TyK::Tuple(v) => return v.into_iter().all(|x| self.parts(x, out)),
            TyK::Opt(x) => {
                if let TyK::Adt(..) = self.k(x) {
                    if self.class_kind(x) == Some(ClassKind::Enum) {
                        self.choose(x);
                    }
                }
                if !self.same_as_opt(x) {
                    out.push(Part::Num(8));
                }
                return self.parts(x, out);
            }
            TyK::Adt(..) => match self.class_kind(t).unwrap() {
                ClassKind::Struct => {
                    let Some(ci) = self.c.class_map.get(&t).copied() else { return false };
                    let fs: Vec<Ty> = self.c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
                    return fs.into_iter().all(|x| self.parts(x, out));
                }
                ClassKind::Enum => match self.choose(t) {
                    Repr::Plain => out.push(Part::Num(if self.variants(t) <= 256 { 8 } else { 32 })),
                    Repr::Value(l) => {
                        out.extend((0..l.ptrs).map(|k| Part::Ptr(k > 0 || !l.low)));
                        out.extend((0..l.words).map(|_| Part::Num(64)));
                        out.extend((0..l.texts).map(|_| Part::Text));
                    }
                    _ => out.push(Part::Ptr(false)),
                },
                _ => out.push(Part::Ptr(true)),
            },
            // the captures of a function: a static object that is aligned to 4 bytes, when there are none
            TyK::Item(_) => out.push(Part::Ptr(false)),
            _ => out.push(Part::Ptr(true)),
        }
        true
    }
    fn variants(&self, t: Ty) -> usize {
        self.c.class_def(self.c.adt(t).expect("enum type").0).variants.len()
    }
    /// How many numbers the low bits of a reference to such an enum tell apart. Up to 8 variants need three bits, and those are free in every address: then the
    /// objects need not lie on multiples of 16, and one with 24 bytes takes 24.
    fn tags(&self, t: Ty) -> u32 {
        if self.variants(t) <= 8 { 8 } else { MOST_TAGS }
    }
    /// The low bits of references to variant `i` of a tagged enum. true: its objects have a type id, which tells the variant.
    fn low_bits(&self, t: Ty, i: u32) -> (u32, bool) {
        let many = self.variants(t) > MOST_TAGS as usize;
        if many && i >= MOST_TAGS - 1 { (MOST_TAGS - 1, true) } else { (i, false) }
    }

    /// Pushes the parts of the value `x`, a name or something in parentheses: pointers as numbers, numbers as u64, texts as they are.
    fn split_value(&mut self, t: Ty, x: &str, out: &mut Vec<String>) {
        match self.k(t) {
            TyK::Int(k) => out.push(format!("(u64)(u{}){x}", k.bits())),
            TyK::Bool => out.push(format!("(u64){x}")),
            TyK::F32 => out.push(format!("(u64)bg_bits32({x})")),
            TyK::F64 => out.push(format!("bg_bits64({x})")),
            TyK::Tuple(v) => v.into_iter().enumerate().for_each(|(i, y)| self.split_value(y, &format!("{x}.f{i}"), out)),
            TyK::Str => out.push(x.to_string()),
            TyK::Opt(y) if self.same_as_opt(y) => self.split_value(y, x, out),
            TyK::Opt(y) => {
                out.push(format!("(u64){x}.has"));
                self.split_value(y, &format!("{x}.v"), out);
            }
            TyK::Adt(..) if self.is_struct(t) => {
                let ci = self.c.class_inst(t).expect("checked class");
                let fs: Vec<Ty> = self.c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
                fs.into_iter().enumerate().for_each(|(i, y)| self.split_value(y, &format!("{x}.{}", self.member(t, i)), out));
            }
            TyK::Adt(..) if self.plain_enum(t) => out.push(format!("(u64)(u32){x}")),
            _ => match self.layout_of(t) {
                Some(l) => {
                    out.extend((0..l.ptrs).map(|k| format!("(uintptr_t){x}.p{k}")));
                    out.extend((0..l.words).map(|k| format!("{x}.w{k}")));
                    out.extend((0..l.texts).map(|k| format!("{x}.s{k}")));
                }
                None => out.push(format!("(uintptr_t){x}")),
            },
        }
    }
    /// The value whose parts are given as C expressions of the types that `split_value` makes; the bits above a number may be anything.
    fn join_value(&mut self, t: Ty, parts: &mut dyn Iterator<Item = String>) -> String {
        let ct = self.cty(t);
        let mut next = || parts.next().expect("a part of the value");
        match self.k(t) {
            TyK::Int(_) => format!("(({ct}){})", next()),
            TyK::Bool => format!("((bool)({} & 1))", next()),
            TyK::F32 => format!("bg_float32((u32){})", next()),
            TyK::F64 => format!("bg_float64({})", next()),
            TyK::Str => next(),
            TyK::Opt(x) if self.same_as_opt(x) => self.join_value(x, parts),
            TyK::Opt(x) => {
                let has = next();
                let v = self.join_value(x, parts);
                format!("(({ct}){{ (bool)({has} & 1), {v} }})")
            }
            TyK::Tuple(v) => {
                let v: Vec<String> = v.into_iter().map(|x| self.join_value(x, parts)).collect();
                format!("(({ct}){{ {} }})", if v.is_empty() { "0".into() } else { v.join(", ") })
            }
            TyK::Adt(..) if self.is_struct(t) => {
                let ci = self.c.class_inst(t).expect("checked class");
                let fs: Vec<Ty> = self.c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
                let v: Vec<String> = fs.into_iter().map(|x| self.join_value(x, parts)).collect();
                format!("(({ct}){{ {} }})", if v.is_empty() { "0".into() } else { v.join(", ") })
            }
            TyK::Adt(..) if self.plain_enum(t) => {
                let bits = if self.variants(t) <= 256 { 8 } else { 32 };
                format!("((i32)(u{bits}){})", next())
            }
            _ => match self.layout_of(t) {
                Some(l) => {
                    let v: Vec<String> = (0..l.ptrs).map(|_| format!("(char*){}", next())).collect::<Vec<_>>().into_iter().chain((0..l.words + l.texts).map(|_| next()).collect::<Vec<_>>()).collect();
                    format!("(({ct}){{ {} }})", v.join(", "))
                }
                None => format!("(({ct}){})", next()),
            },
        }
    }

    // ---------------------------------------------------------------- C text

    /// C members of an enum that is a value
    pub fn value_members(&self, t: Ty) -> String {
        let l = self.layout_of(t).expect("an enum that is a value");
        (0..l.ptrs).map(|k| format!("char* p{k}; ")).chain((0..l.words).map(|k| format!("u64 w{k}; "))).chain((0..l.texts).map(|k| format!("CyS s{k}; "))).collect()
    }
    /// The pointers and texts in it
    pub fn value_ptrs(&self, t: Ty, at: &str) -> Vec<String> {
        self.layout_of(t).map_or(vec![], |l| (0..l.ptrs).map(|k| format!("{at}.p{k}")).chain((0..l.texts).map(|k| format!("{at}.s{k}{}", text::MARK))).collect())
    }

    /// The tag of an enum value `v`, which is written once, and the tag of variant `i`
    pub fn enum_tag(&self, t: Ty, v: &str) -> String {
        match self.repr(t) {
            Repr::Plain => v.to_string(),
            Repr::Value(l) if l.low => format!("((uintptr_t){v}.p0 & 7)"),
            Repr::Value(_) => format!("(u8){v}.w0"),
            Repr::Tagged if self.variants(t) > MOST_TAGS as usize => format!("bg_enum_tag({v})"),
            Repr::Tagged => format!("((uintptr_t){v} & {})", self.tags(t) - 1),
            Repr::Object => format!("{v}->tid"),
        }
    }
    /// Test that `v` is variant `i`
    pub fn enum_is(&mut self, t: Ty, v: &str, i: u32) -> String {
        match self.repr(t) {
            Repr::Tagged if !self.low_bits(t, i).1 => format!("(((uintptr_t){v} & {}) == {i})", self.tags(t) - 1),
            _ => format!("({} == {})", self.enum_tag(t, v), self.enum_case(t, i)),
        }
    }
    pub fn enum_case(&mut self, t: Ty, i: u32) -> String {
        match self.repr(t) {
            Repr::Plain => i.to_string(),
            Repr::Value(_) => (i + 1).to_string(),
            Repr::Tagged if !self.low_bits(t, i).1 => i.to_string(),
            _ => self.variant_tid(t, i).to_string(), // at least 16
        }
    }
    /// Payload `k` of the value `v`, which is of variant `i`
    pub fn enum_field(&mut self, t: Ty, i: u32, k: u32, v: &str) -> String {
        let n = self.tname(t);
        self.cty(t);
        let l = match self.repr(t) {
            Repr::Plain => unreachable!("an enum without payloads"),
            Repr::Object => return format!("(({n}_{i}*){v})->f{k}"),
            Repr::Tagged => return format!("(({n}_{i}*)((char*){v} - {}))->f{k}", self.low_bits(t, i).0),
            Repr::Value(l) => l,
        };
        let ci = self.c.class_inst(t).expect("checked class");
        let ft = self.c.class_insts[ci].variants[i as usize].1[k as usize].1;
        let slots = &l.slots[i as usize][k as usize];
        let name = v.trim_start_matches("g->").bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_');
        let x = if slots.len() < 2 || name { v.to_string() } else { self.tmp() };
        let parts: Vec<String> = slots.iter().map(|s| match s {
            Slot::Ptr(0) if l.low => format!("((uintptr_t){x}.p0 - {})", i + 1),
            Slot::Ptr(k) => format!("{x}.p{k}"),
            Slot::Bits(w, 0) => format!("{x}.{}", l.word(*w)),
            Slot::Bits(w, s) => format!("({x}.{} >> {s})", l.word(*w)),
            Slot::Text(k) => format!("{x}.s{k}"),
        }).collect();
        let r = self.join_value(ft, &mut parts.into_iter());
        if x == v { r } else { format!("({{ {n} {x} = {v}; {r}; }})") }
    }
    /// A new value of variant `i`; `v`: the payloads
    pub fn enum_new(&mut self, t: Ty, i: u32, v: &[TE]) -> String {
        let n = self.tname(t);
        self.cty(t);
        let l = match self.repr(t) {
            Repr::Plain => return format!("{i}"),
            Repr::Value(l) => l,
            r => {
                let tagged = matches!(r, Repr::Tagged);
                let (low, header) = if tagged { self.low_bits(t, i) } else { (0, true) };
                if v.is_empty() && !header {
                    // no object: an address that no object has
                    return format!("((CyEnum*)(uintptr_t){})", MOST_TAGS + i);
                }
                let tid = self.variant_tid(t, i);
                if v.is_empty() {
                    if self.singles.insert((self.c.t.sh(t), i)) {
                        writeln!(self.data, "static CyObj __attribute__((aligned(16))) U{n}_{i} = {{ {tid}, 0 }};").unwrap();
                    }
                    return if tagged { format!("((CyEnum*)((char*)&U{n}_{i} + {low}))") } else { format!("(&U{n}_{i})") };
                }
                let new = self.alloc_text(&format!("{n}_{i}"), (10 + i, t), tid);
                // the memory of a parent before that of its children, as in new_object
                let (early, t) = (v.iter().any(super::exprs::makes_objects), self.tmp());
                let r = if tagged { format!("(CyEnum*)((char*){t} + {low})") } else { format!("(CyObj*){t}") };
                let value = self.seq_all(v, |_, x| {
                    let sets: String = x.iter().enumerate().map(|(k, s)| format!("{t}->f{k} = {s}; ")).collect();
                    if early { format!("({{ {sets}{r}; }})") } else { format!("({{ {n}_{i}* {t} = {new}; {sets}{r}; }})") }
                });
                return if early { format!("({{ {n}_{i}* const {t} = {new}; {value}; }})") } else { value };
            }
        };
        self.seq_all(v, |g, x| {
            let (mut pre, mut ptrs, mut words, mut texts) = (String::new(), vec!["0".to_string(); l.ptrs as usize], vec![String::new(); (l.words + l.texts) as usize], vec![None; l.texts as usize]);
            for ((a, x), slots) in v.iter().zip(x).zip(&l.slots[i as usize]) {
                let name = if slots.len() == 1 { format!("({x})") } else {
                    // also when there is nothing to store: it is evaluated
                    let (y, ct) = (g.tmp(), g.cty(a.ty));
                    write!(pre, "{ct} {y} = {x}; ").unwrap();
                    y
                };
                let mut parts = vec![];
                g.split_value(a.ty, &name, &mut parts);
                for (s, p) in slots.iter().zip(parts) {
                    match s {
                        Slot::Ptr(k) => ptrs[*k as usize] = p,
                        Slot::Text(k) => texts[*k as usize] = Some(p),
                        Slot::Bits(w, s) => {
                            let o = &mut words[*w as usize];
                            write!(o, "{}{p}{}", if o.is_empty() { "" } else { " | " }, if *s == 0 { String::new() } else { format!(" << {s}") }).unwrap();
                        }
                    }
                }
            }
            if l.low {
                ptrs[0] = format!("({} + {})", ptrs[0], i + 1);
            } else {
                words[0] = if words[0].is_empty() { format!("{}", i + 1) } else { format!("{} | {}", words[0], i + 1) };
            }
            let inside: Vec<String> = words.split_off(l.words as usize);
            let texts = texts.into_iter().zip(inside.into_iter().rev()).map(|(t, w)| t.unwrap_or_else(|| if w.is_empty() { "CY_S_NONE".into() } else { format!("CY_SS({w}, 0)") }));
            let all: Vec<String> = ptrs.into_iter().map(|p| if p == "0" { p } else { format!("(char*)(uintptr_t){p}") }).chain(words.into_iter().map(|w| if w.is_empty() { "0".into() } else { w })).chain(texts).collect();
            let r = format!("(({n}){{ {} }})", all.join(", "));
            if pre.is_empty() { r } else { format!("({{ {pre}{r}; }})") }
        })
    }

    /// A number that only the same value has: `x is y` and the search for cycles compare it.
    pub fn value_key(&self, t: Ty, v: &str) -> String {
        let l = self.layout_of(t).expect("an enum that is a value");
        let all = (0..l.ptrs).map(|k| format!("(u64)(uintptr_t){v}.p{k}")).chain((0..l.words).map(|k| format!("{v}.w{k}"))).chain((0..2 * l.texts).map(|k| format!("{v}.s{}.{}", k / 2, if k % 2 == 0 { "a" } else { "b" })));
        format!("({} | 1)", all.fold("0".to_string(), |h, x| format!("cy_hash_combine({h}, {x})")))
    }
    /// The same bits
    pub fn value_same(&self, t: Ty, a: &str, b: &str) -> String {
        let l = self.layout_of(t).expect("an enum that is a value");
        let all: Vec<String> = (0..l.ptrs).map(|k| format!("p{k}")).chain((0..l.words).map(|k| format!("w{k}"))).chain((0..2 * l.texts).map(|k| format!("s{}.{}", k / 2, if k % 2 == 0 { "a" } else { "b" }))).map(|m| format!("{a}.{m} == {b}.{m}")).collect();
        all.join(" && ")
    }
    /// Are two values equal when all their bits are? Not with floats, texts and so on.
    pub fn only_whole_numbers(&mut self, t: Ty) -> bool {
        match self.k(t) {
            TyK::Int(_) | TyK::Bool => true,
            TyK::Opt(x) => !self.is_ptr(x) && self.only_whole_numbers(x),
            TyK::Tuple(v) => v.into_iter().all(|x| self.only_whole_numbers(x)),
            TyK::Adt(..) if self.class_kind(t) == Some(ClassKind::Enum) && !self.is_ptr(t) => {
                let ci = self.c.class_inst(t).expect("checked class");
                let fs: Vec<Ty> = self.c.class_insts[ci].variants.iter().flat_map(|v| v.1.iter().map(|f| f.1)).collect();
                !self.c.dunders.contains_key(&(self.c.t.sh(t), "__eq__")) && fs.into_iter().all(|x| self.only_whole_numbers(x))
            }
            _ => false,
        }
    }

    // ---------------------------------------------------------------- optionals

    /// Does `T?` need no more room than T, because a null pointer, a text of zeros or an enum with tag 0 means None?
    pub fn same_as_opt(&self, x: Ty) -> bool {
        self.is_ptr(x) || self.is_text(x) || self.value_enum(x)
    }
    /// The same question for the type `T?`
    pub fn thin(&self, t: Ty) -> bool {
        matches!(self.c.t.k(t), TyK::Opt(x) if self.same_as_opt(*x))
    }
    /// A test that `v`, of an optional type or of one where 0 is no value, is there
    pub fn there(&self, t: Ty, v: &str) -> String {
        let x = match self.c.t.k(t) {
            TyK::Opt(x) => *x,
            _ => t,
        };
        match self.layout_of(x) {
            Some(l) => if l.low { format!("({v}.p0 != 0)") } else { format!("((u8){v}.w0 != 0)") },
            None if self.is_text(x) => format!("cy_s_has({v})"),
            None if self.is_ptr(x) => format!("({v} != 0)"),
            None => format!("{v}.has"),
        }
    }
    /// The value of an optional that is not None
    pub fn inner(&self, t: Ty, v: &str) -> String {
        match self.c.t.k(t) {
            TyK::Opt(x) if !self.same_as_opt(*x) => format!("{v}.v"),
            _ => v.to_string(),
        }
    }
    /// A type whose zero is no value of it: it tells whether something was assigned.
    pub fn never_zero(&self, t: Ty) -> bool {
        !matches!(self.c.t.k(t), TyK::Opt(_)) && self.same_as_opt(t)
    }

    // ---------------------------------------------------------------- objects without a header

    /// Size and alignment of the C type
    pub fn c_size(&mut self, t: Ty) -> (i64, i64) {
        match self.k(t) {
            TyK::Int(k) => (k.bits() as i64 / 8, k.bits() as i64 / 8),
            TyK::Bool => (1, 1),
            TyK::F32 => (4, 4),
            TyK::Str => (16, 8),
            TyK::Opt(x) if self.same_as_opt(x) => self.c_size(x),
            TyK::Opt(x) => struct_size(&[(1, 1), self.c_size(x)]),
            TyK::Tuple(v) => {
                let v: Vec<_> = v.into_iter().map(|x| self.c_size(x)).collect();
                struct_size(&v)
            }
            TyK::Adt(..) if self.is_struct(t) => {
                let ci = self.c.class_inst(t).expect("checked class");
                let fs: Vec<Ty> = self.c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
                let v: Vec<_> = fs.into_iter().map(|x| self.c_size(x)).collect();
                struct_size(&v)
            }
            TyK::Adt(..) if self.plain_enum(t) => (4, 4),
            _ => self.layout_of(t).map_or((8, 8), |l| (l.size() as i64 * 8, 8)),
        }
    }
    /// Sizes of the members of a class, without the header, in the order of `define`
    fn class_members(&mut self, t: Ty) -> Vec<(i64, i64)> {
        let ci = self.c.class_inst(t).expect("checked class");
        let fields: Vec<Ty> = self.c.class_insts[ci].fields.iter().map(|f| f.ty).collect();
        let mut out = vec![];
        for i in self.field_order(t) {
            let has = self.has_field(t, i as u32);
            if has == Has::Never {
                continue;
            }
            if self.field_header(t, i as u32) {
                out.push((32, 8)); // CY_LIST_FIELDS
                continue;
            }
            match (self.field_inside(t, i as u32), self.k(fields[i])) {
                (Some(n), TyK::List(x)) => {
                    let (size, align) = self.c_size(x);
                    out.push(struct_size(&[(32, 8), (size * n, align)]));
                }
                _ => out.push(self.c_size(fields[i])),
            }
            if has == Has::Flag {
                out.push((1, 1));
            }
        }
        out
    }

    /// Order of the payloads of a variant in its object: large ones first, so that no room is lost between them. When the object has a
    /// header, small ones that fit next to the type id come before the others.
    pub fn payload_order(&mut self, t: Ty, i: u32) -> Vec<usize> {
        let ci = self.c.class_inst(t).expect("checked class");
        let fs: Vec<Ty> = self.c.class_insts[ci].variants[i as usize].1.iter().map(|f| f.1).collect();
        let sizes: Vec<(i64, i64)> = fs.into_iter().map(|x| self.c_size(x)).collect();
        let mut order: Vec<usize> = (0..sizes.len()).collect();
        order.sort_by_key(|k| -sizes[*k].1);
        if self.bare((10 + i, t)).is_some() {
            return order;
        }
        let (mut near, mut room) = (vec![], 4);
        order.retain(|k| {
            let fits = sizes[*k].1 <= 4 && sizes[*k].0 <= room;
            if fits {
                room -= sizes[*k].0;
                near.push(*k);
            }
            !fits
        });
        near.extend(order);
        near
    }

    pub fn bare_class(&mut self, t: Ty) -> bool {
        self.class_kind(t) == Some(ClassKind::Class) && self.bare((0, t)).is_some()
    }
    /// The number of a type whose objects have no header, or None when they have one: key (0, class) or (10 + variant, enum), as in `tids`
    pub fn bare(&mut self, key: (u32, Ty)) -> Option<u32> {
        // the base class of a generic class may be written with type variables: Box[T] for Box[int]
        let key = (key.0, self.c.t.resolve(key.1));
        if let Some(b) = self.bares.get(&key) {
            return *b;
        }
        let small = self.wants_no_header(key.0, key.1) && (self.bares.values().flatten().count() as u32) < MOST_BARE;
        let b = small.then(|| self.bares.values().flatten().count() as u32);
        self.bares.insert(key, b);
        b
    }
    fn wants_no_header(&mut self, kind: u32, t: Ty) -> bool {
        // other threads get copies of objects, whose types are in their headers
        if self.travels(t) || self.c.uses_python {
            return false;
        }
        let ci = self.c.class_inst(t).expect("checked class");
        // size of a slot: of an object without a header, of a tagged reference, or any other (cypra.h)
        let slot = |n: i64| (n + 15) / 16 * 16;
        let plain = |n: i64| if n <= 16 { 16 } else if n <= 128 { (n + 7) / 8 * 8 } else { slot(n) };
        // without the header a slot on a multiple of 8 is always smaller, but a type has blocks of its own then: only where that is a fifth of the memory
        let saves = |bare: i64, with: i64| slot(bare) < plain(with) || plain(bare) * 5 <= plain(with) * 4;
        if kind > 0 {
            if !matches!(self.repr(t), Repr::Tagged) || self.low_bits(t, kind - 10).1 {
                return false;
            }
            let fs: Vec<Ty> = self.c.class_insts[ci].variants[kind as usize - 10].1.iter().map(|f| f.1).collect();
            let leaf = !fs.iter().any(|x| self.has_ptrs(*x));
            let mut v: Vec<(i64, i64)> = fs.into_iter().map(|x| self.c_size(x)).collect();
            v.sort_by_key(|s| -s.1);
            let (size, _) = struct_size(&v);
            // small numbers fit in front of the others, next to the type id
            let mut room = 4;
            v.retain(|s| {
                let fits = s.1 <= 4 && s.0 <= room;
                room -= if fits { s.0 } else { 0 };
                !fits
            });
            v.insert(0, (8, 8));
            let with = struct_size(&v).0;
            return size <= 256 && (if self.tags(t) == 8 { saves(size, with) } else { slot(size) < slot(with) } || leaf);
        }
        let x = &self.c.class_insts[ci];
        if self.class_kind(t) != Some(ClassKind::Class) || x.parent.is_some() || !x.traits.is_empty() || self.hashed.contains(&t) {
            return false;
        }
        let parents: Vec<Ty> = self.c.class_insts.iter().filter_map(|y| y.parent).collect();
        if parents.into_iter().any(|p| self.c.t.resolve(p) == t) {
            return false;
        }
        // The object would have the same address as a list that is its first member, and id() and the search for cycles tell objects by address.
        let first = self.field_order(t).into_iter().map(|i| i as u32).find(|i| self.has_field(t, *i) != Has::Never);
        if first.is_some_and(|i| self.field_header(t, i) || self.field_inside(t, i).is_some()) {
            return false;
        }
        let x = &self.c.class_insts[ci];
        let fs: Vec<Ty> = x.fields.iter().map(|f| f.ty).collect();
        let (v, leaf) = (self.class_members(t), !fs.into_iter().any(|x| self.has_ptrs(x)));
        let (size, _) = struct_size(&v);
        size <= 256 && (saves(size, struct_size(&[&[(8, 8)], &v[..]].concat()).0) || leaf)
    }

    /// Classes that the program passes to hash(): the header has the number that it gives them, the same in every run. Dictionaries and
    /// sets are content with the address when there is no header, and then need not look at the object.
    fn find_hashed(&mut self) {
        let mut todo: Vec<Ty> = vec![];
        for x in &self.c.insts {
            stmts::deep(&x.body.stmts, &mut |e| if let TX::Op("hash", v) = &e.k { todo.push(v[0].ty) }, &mut |_| {});
        }
        while let Some(t) = todo.pop() {
            let t = self.c.t.resolve(t);
            if !self.hashed.insert(t) {
                continue;
            }
            match self.c.t.k(t) {
                TyK::Adt(..) => if let Some(i) = self.c.class_map.get(&t) {
                    let x = &self.c.class_insts[*i];
                    todo.extend(x.fields.iter().map(|f| f.ty).chain(x.variants.iter().flat_map(|v| v.1.iter().map(|f| f.1))));
                },
                _ => todo.extend(self.c.t.children(t)),
            }
        }
    }

    /// C text that makes a zeroed object of struct `n`
    pub fn alloc_text(&mut self, n: &str, key: (u32, Ty), tid: Tid) -> String {
        match self.bare(key) {
            Some(k) if key.0 == 0 || self.tags(key.1) == 8 => format!("cy_alloc_bare8(sizeof({n}), W{k}, {tid})"),
            Some(k) => format!("cy_alloc_bare(sizeof({n}), W{k}, {tid})"),
            None if key.0 > 0 && matches!(self.repr(key.1), Repr::Tagged) && self.tags(key.1) > 8 => format!("cy_alloc16(sizeof({n}), {tid})"),
            None => format!("cy_alloc(sizeof({n}), {tid})"),
        }
    }
    /// The numbers of the types without headers in the running program, by the order in which they turned up. They follow the names, so that a
    /// change in one function leaves the C code of the others as it was.
    pub fn bare_numbers(&self) -> Vec<u32> {
        let mut all: Vec<(String, u32, u32)> = self.bares.iter().filter_map(|((kind, t), k)| k.map(|k| (self.c.t.show(*t), *kind, k))).collect();
        all.sort();
        let mut out = vec![0; all.len()];
        all.into_iter().enumerate().for_each(|(n, x)| out[x.2 as usize] = n as u32);
        out
    }
    /// How many there are, rounded up, for gen.h
    pub fn bare_define(&self) -> String {
        match self.bares.values().flatten().count().next_multiple_of(8) {
            0 => String::new(),
            n => format!("#define BG_BARE {n}\n"),
        }
    }
}
