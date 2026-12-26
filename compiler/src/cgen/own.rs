//! Lists that only one function knows: `word = []` that a loop fills and that is then decoded, joined or counted. `settle_own` in sites.rs finds
//! the variables. The header of such a list is a C variable (BG_OWN in gen.h), and gcc keeps length, capacity and address of the elements in
//! registers as long as no function gets the address of the header. The first elements live on the stack, so that a short list never needs the
//! heap, and the next round of a loop uses the memory of the last one again. For all other code it is an ordinary list.
use super::exprs::{const_val, te};
use super::*;
use crate::ast::BinOp;
use crate::check::constants::{each_block, each_statement};

/// A variable of the current function, or (true) one of a module that only the code of the module uses
pub type Var = (bool, u32);

/// Bytes for the first elements on the stack. What a list does not use of them costs nothing, but one that outgrows them asks the heap two or
/// three times in every call: the way down through a tree of a million nodes keeps about 20 cells of 24 bytes in its list. Much more is not
/// good either, because gcc puts functions with large frames into others only until the frame has some thousand bytes.
const ROOM: i64 = 512;
/// The same in functions that an operator or a sort may call, see `behind_operators`: they may be waiting many times
const HIDDEN_ROOM: i64 = 120;
/// The same when the program writes out more elements
const MAX_ROOM: i64 = 1024;
/// Longer texts are put together in a place of their own before a list gets them.
const MAX_PIECE: i64 = 160;
/// The same in functions that may call themselves: every call that waits needs its part of the stack
const DEEP_ROOM: i64 = 64;
/// The room on the stack is as large as the last lists needed, see makers.rs.
pub const LEARNED: i64 = -2;
/// Instead of a number of elements: the list is only looked at, and it is always `s.encode()`. Its header shows the bytes of the text.
pub const VIEW: i64 = -1;

impl Gen<'_> {
    /// How many elements get memory on the stack; `known`: the length of the longest list that is written out
    pub fn own_room(&self, t: Ty, known: i64, hidden: bool) -> i64 {
        let (size, room) = (self.bytes_of(t), if hidden { HIDDEN_ROOM } else { ROOM });
        let n = (room / size).max(1);
        if known > n && known * size <= MAX_ROOM { known } else if size > room { 0 } else { n }
    }
    pub fn deep_room(&self, t: Ty) -> i64 { DEEP_ROOM / self.bytes_of(t) }
    /// About how many bytes a value of this type takes in a list
    pub fn bytes_of(&self, t: Ty) -> i64 {
        match self.k(t) {
            TyK::Int(k) => k.bits() as i64 / 8,
            TyK::Bool => 1,
            TyK::F32 => 4,
            TyK::Str => 16,
            TyK::Tuple(v) => v.iter().map(|x| self.bytes_of(*x).max(8)).sum::<i64>().max(1),
            _ if self.value_enum(t) => self.value_bytes(t),
            TyK::Opt(x) if self.same_as_opt(x) => self.bytes_of(x),
            TyK::Opt(x) => 8 + self.bytes_of(x),
            TyK::Adt(..) if self.is_struct(t) => {
                let fields: Vec<Ty> = self.c.class_map.get(&self.c.t.sh(t)).map(|c| self.c.class_insts[*c].fields.iter().map(|f| f.ty).collect()).unwrap_or_default();
                fields.into_iter().map(|x| self.bytes_of(x).max(8)).sum::<i64>().max(1)
            }
            _ => 8,
        }
    }

    /// The room of the list `e` when it is such a variable of the current function
    pub fn own_list(&self, e: &TE) -> Option<i64> {
        self.f.own.get(&var_of(e)?).copied()
    }
    /// Does `e` stand for such a list, or for the variable of the comprehension that fills it?
    pub fn fills_own(&self, e: &TE) -> bool {
        self.own_list(e).is_some() || matches!(e.k, TX::Local(l) if self.f.filled.contains(&l))
    }
    pub fn declare_own(&mut self, o: &mut String, v: Var, t: Ty, room: i64) {
        let TyK::List(et) = self.k(t) else { unreachable!("list type") };
        let (ct, x) = (self.cty(t), c_name(v));
        let (ec, n, tid) = (self.cty(et), ct.trim_end_matches('*'), self.tid(t));
        if room == VIEW {
            writeln!(o, "  CyS text_{x} = CY_S_EMPTY; BG_OWN0({n}, {n}_keep_, {x}, {tid});").unwrap();
        } else if room == LEARNED {
            let (k, false) = (self.f.rooms[&v.1], v.0) else { unreachable!("a variable of a function") };
            writeln!(o, "  static u32 room{k};\n  BG_OWN_ROOM({n}, {ec}, {n}_end_, {x}, {tid}, {}, room{k});", self.buf_tid(t)).unwrap();
        } else if room == 0 {
            writeln!(o, "  BG_OWN0({n}, {n}_end_, {x}, {tid});").unwrap();
        } else {
            writeln!(o, "  BG_OWN({n}, {ec}, {n}_end_, {x}, {tid}, {}, {room});", self.buf_tid(t)).unwrap();
        }
        if self.f.tries {
            // an exception that is caught here must find it as it was
            writeln!(o, "  CY_ESC(own_{x});{}", if room > 0 { format!(" CY_ESC(first_{x});") } else if room == VIEW { format!(" CY_ESC(text_{x});") } else { String::new() }).unwrap();
        }
    }

    /// `v = value` for such a variable. The new elements may be made from the old ones.
    pub fn set_own(&mut self, o: &mut String, p: &TE, room: i64, v: &TE) {
        let (t, me) = (p.ty, var_of(p).expect("a variable"));
        let to = c_name(me);
        let TyK::List(et) = self.k(t) else { unreachable!("list type") };
        let (n, ec, first, loc) = (self.tname(t), self.cty(et), first(me, room), self.loc(v.sp));
        if room == VIEW {
            let TX::Op("str.encode", a) = &v.k else { unreachable!("a view of a text") };
            let x = self.ex(&a[0]);
            writeln!(o, "{{ const CyS x_ = {x}; text_{to}.a = x_.a; text_{to}.b = x_.b; }} {to}->data = (u8*)CY_S_DATA(text_{to}); CY_SET_LEN({to}, cy_s_size(text_{to})); CY_SET_CAP({to}, CY_LEN({to}));").unwrap();
            return;
        }
        match &v.k {
            // a new list that another core has made
            _ if self.is_ready(v) => {
                let x = self.ex(v);
                writeln!(o, "{n}_take({to}, {first}, {x});").unwrap();
            }
            TX::List(items) if items.is_empty() => writeln!(o, "{n}_restart({to}, {first}, 0, NULL);").unwrap(),
            TX::List(items) if items.len() > 4 && items.iter().all(|x| self.is_constant(x)) => {
                let k = self.constant_array(t, items);
                writeln!(o, "{n}_restart({to}, {first}, {0}, NULL); memcpy((void*){to}->data, {k}, sizeof {k}); CY_SET_LEN({to}, {0});", items.len()).unwrap();
            }
            TX::List(items) => {
                let mut sets = String::new();
                o.push_str("{ ");
                for (k, x) in items.iter().enumerate() {
                    let (x, t) = (self.ex(x), self.tmp());
                    write!(o, "{ec} {t} = {x}; ").unwrap();
                    write!(sets, "{to}->data[{k}] = {t}; ").unwrap();
                }
                writeln!(o, "{n}_restart({to}, {first}, {0}, NULL); {sets}CY_SET_LEN({to}, {0}); }}", items.len()).unwrap();
            }
            TX::Bytes(b) => {
                let (k, text) = (self.tmp(), b.iter().map(|x| format!("{x},")).collect::<String>());
                writeln!(o, "{{ static const u8 {k}[] = {{ {text}0 }}; {n}_restart({to}, {first}, {0}, NULL); memcpy({to}->data, {k}, {0}); CY_SET_LEN({to}, {0}); }}", b.len()).unwrap();
            }
            TX::Op("repeat", a) if matches!(&a[0].k, TX::List(x) if x.len() == 1) => {
                let TX::List(items) = &a[0].k else { unreachable!() };
                let x = self.seq(&[&items[0], &a[1]], |_, x| format!("{n}_refill({to}, {first}, {}, {}, {loc})", x[0], x[1]));
                writeln!(o, "{x};").unwrap();
            }
            TX::Op("list.zeroed", a) => {
                let (x, z) = (self.ex(&a[0]), if self.zero(et) == "0" { format!("({ec})0") } else { format!("(({ec}){{0}})") });
                writeln!(o, "{n}_refill({to}, {first}, {z}, {x}, {loc});").unwrap();
            }
            TX::Op("str.encode", a) => {
                let s = self.tmp();
                if self.is_built(&a[0]) {
                    write!(o, "{{ CySB {s}; cy_sb_init(&{s}); ").unwrap();
                    self.piece(o, &format!("&{s}"), &a[0]);
                    writeln!(o, "{n}_restart({to}, {first}, {s}.len, NULL); {n}_add_raw({to}, (const u8*){s}.p, {s}.len); }}").unwrap();
                } else {
                    let x = self.ex(&a[0]);
                    writeln!(o, "{{ const CyS {s} = {x}; {n}_restart({to}, {first}, cy_s_size({s}), NULL); {n}_add_raw({to}, (const u8*)CY_S_DATA({s}), cy_s_size({s})); }}").unwrap();
                }
            }
            // a list that is filled as in a comprehension is filled in its place; an exception that is caught here would show it half done
            TX::Block(b, r) if !self.f.tries && self.only_filled(b, r) && !mentions(v, me) => {
                let TX::Local(c) = &r.k else { unreachable!() };
                writeln!(o, "{n}_restart({to}, {first}, 0, NULL); v{c} = {to};").unwrap();
                self.f.filled.insert(*c);
                self.block(o, &b[1..]);
            }
            TX::Slice(..) | TX::Op("list.copy", _) if !mentions(v, me) => {
                let mut pre = String::new();
                if let Some(w) = self.list_view(&mut pre, v) {
                    writeln!(o, "{{ {pre}{n}_restart({to}, {first}, CY_LEN({w}), NULL); {n}_add_raw({to}, ({w})->data, CY_LEN({w})); }}").unwrap();
                } else {
                    let x = self.ex_value(v);
                    writeln!(o, "{n}_take({to}, {first}, {x});").unwrap();
                }
            }
            // xs = xs[1:]: what stays moves to the front. Nobody can see that it is the same list.
            TX::Slice(b, p) if var_of(b) == Some(me) && p[2].is_none() => {
                let (has, zero) = (p[0].is_some() as u8 | (p[1].is_some() as u8) << 1, te(TX::Int(0), INT, v.sp));
                let x = self.seq(&[p[0].as_deref().unwrap_or(&zero), p[1].as_deref().unwrap_or(&zero)], |_, x| format!("{n}_cut({to}, {}, {}, {has})", x[0], x[1]));
                writeln!(o, "{x};").unwrap();
            }
            // xs = xs + [y]
            TX::Bin(BinOp::Add, a, b) if var_of(a) == Some(me) => {
                let x = self.extend_with(a, b).unwrap_or_else(|| {
                    let y = self.ex(b);
                    format!("{n}_extend({to}, {y})")
                });
                writeln!(o, "{x};").unwrap();
            }
            // what the analysis takes for new lists that nobody else knows
            TX::Bin(..) | TX::Slice(..) | TX::Block(..) | TX::Op(..) => {
                let x = self.ex_value(v);
                writeln!(o, "{n}_take({to}, {first}, {x});").unwrap();
            }
            _ => unreachable!("a list that only one function knows"),
        }
    }

    /// Code for the end of a region: these lists get new values in it, and what they are then is not used after it, but memory that belongs to the
    /// region must not stay in their C variables.
    pub fn drop_own(&mut self, body: &[TS]) -> String {
        if self.f.own.is_empty() {
            return String::new();
        }
        let mut set: BTreeMap<Var, (Ty, i64)> = BTreeMap::new();
        stmts::deep(body, &mut |_| {}, &mut |s| if let SX::Set(p, _) = &s.k {
            if let Some(room) = self.own_list(p) { set.insert(var_of(p).unwrap(), (p.ty, room)); }
        });
        let text = |v: Var, room: i64| if room == VIEW { format!("text_{} = CY_S_EMPTY; ", c_name(v)) } else { String::new() };
        set.into_iter().map(|(v, (t, room))| format!("{}_drop({}, {}); {}", self.tname(t), c_name(v), first(v, room), text(v, room))).collect()
    }

    /// `[...]` that starts empty in a variable of its own and is only appended to: [c = [], ...], c
    fn only_filled(&self, b: &[TS], r: &TE) -> bool {
        let ([TS { k: SX::Set(p, TE { k: TX::List(x), .. }), .. }, ..], TX::Local(c)) = (b, &r.k) else { return false };
        let v = &self.f.locals[*c as usize];
        matches!(p.k, TX::Local(l) if l == *c) && x.is_empty() && v.store == Store::Plain && !v.flag && v.name.starts_with('$') && self.own_list(r).is_none()
    }

    // ---------------------------------------------------------------- lists that are only looked at

    /// The list `e` for code that neither keeps nor changes it, without making an object: `pre` gets statements, and the result is the address
    /// of a header on the stack. It is valid as long as the list that it is a part of does not change.
    pub fn list_view(&mut self, pre: &mut String, e: &TE) -> Option<String> {
        if off("views") {
            return None;
        }
        let TyK::List(et) = self.k(e.ty) else { return None };
        if matches!(self.k(et), TyK::Unit | TyK::Never) || self.home_of(e).is_some() || self.is_ready(e) {
            return None;
        }
        let (n, ec) = { self.cty(e.ty); (self.tname(e.ty), self.cty(et)) };
        let (w, a) = (self.tmp(), self.tmp());
        let (data, len) = match &e.k {
            TX::Bytes(b) => {
                write!(pre, "static const u8 {a}[] = {{ {}0 }}; ", b.iter().map(|x| format!("{x},")).collect::<String>()).unwrap();
                (a, b.len().to_string())
            }
            TX::List(v) if (3..=4096).contains(&v.len()) && v.iter().all(|x| self.is_constant(x)) => (self.constant_array(e.ty, v), v.len().to_string()),
            TX::List(v) if (1..=16).contains(&v.len()) => {
                write!(pre, "{ec} {a}[{}]; ", v.len()).unwrap();
                for (k, x) in v.iter().enumerate() {
                    let x = self.ex(x);
                    write!(pre, "{a}[{k}] = {x}; ").unwrap();
                }
                (a, v.len().to_string())
            }
            TX::Op("str.encode", v) => {
                if self.is_built(&v[0]) {
                    write!(pre, "CySB {a}; cy_sb_init(&{a}); ").unwrap();
                    self.piece(pre, &format!("&{a}"), &v[0]);
                    (format!("{a}.p"), format!("{a}.len"))
                } else {
                    let x = self.ex(&v[0]);
                    write!(pre, "const CyS {a} = {x}; ").unwrap();
                    (format!("CY_S_DATA({a})"), format!("cy_s_size({a})"))
                }
            }
            TX::Op("list.copy", v) if self.k(v[0].ty) == self.k(e.ty) => {
                let x = self.ex(&v[0]);
                write!(pre, "{n}* const {a} = {x}; ").unwrap();
                (format!("{a}->data"), format!("CY_LEN({a})"))
            }
            TX::Slice(b, p) if p[2].is_none() => {
                let zero = te(TX::Int(0), INT, e.sp);
                let has = p[0].is_some() as u8 | (p[1].is_some() as u8) << 1;
                let v = [&**b, p[0].as_deref().unwrap_or(&zero), p[1].as_deref().unwrap_or(&zero)];
                // s.encode()[a:b]: a part of the bytes of the text
                let text = if let TX::Op("str.encode", s) = &b.k { Some(&s[0]).filter(|s| !self.is_built(s) && self.eff(s) < 2 && v[1..].iter().all(|x| self.eff(x) < 2)) } else { None };
                if let Some(s) = text {
                    let (s, from, to, t) = (self.ex(s), self.ex(v[1]), self.ex(v[2]), self.tmp());
                    write!(pre, "const CyS {t} = {s}; i64 {a}; const i64 n{a} = cy_slice1(cy_s_size({t}), {from}, {to}, {has}, &{a}); {n} {w} = BG_VIEW(CY_S_DATA({t}) + {a}, n{a}); ").unwrap();
                    return Some(format!("&{w}"));
                }
                let mut x: Vec<String> = v.iter().map(|x| self.ex(x)).collect();
                if v.iter().any(|x| self.eff(x) > 0) {
                    for (k, e) in v.iter().enumerate().filter(|(_, e)| !matches!(e.k, TX::Int(_))) {
                        let (t, ct) = (self.tmp(), self.cty(e.ty));
                        write!(pre, "{ct} const {t} = {}; ", x[k]).unwrap();
                        x[k] = t;
                    }
                }
                write!(pre, "i64 {a}; const i64 n{a} = cy_slice1(CY_LEN({}), {}, {}, {has}, &{a}); ", x[0], x[1], x[2]).unwrap();
                (format!("{}->data + {a}", x[0]), format!("n{a}"))
            }
            _ => return None,
        };
        write!(pre, "{n} {w} = BG_VIEW({data}, {len}); ").unwrap();
        Some(format!("&{w}"))
    }
    fn look(&mut self, e: &TE) -> String {
        self.cty(e.ty);
        format!("{} w_ = BG_VIEW({1}->data, CY_LEN({1})); ", self.tname(e.ty), self.ex(e))
    }
    /// `return text.decode()`: the list ends here, and nobody else knows it, so a long text takes its bytes instead of a copy. Not when anything
    /// runs between this and the end of the function (`finally`, the end of a region that takes back what the function made).
    pub fn last_decode(&mut self, v: &TE) -> Option<String> {
        let TX::Op("bytes.decode", a) = &v.k else { return None };
        if !self.f.cleanups.is_empty() || self.f.tries || !matches!(a[0].k, TX::Local(_)) || self.own_list(&a[0]).is_none() {
            return None;
        }
        let (l, loc, t) = (self.ex(&a[0]), self.loc(v.sp), self.tmp());
        // when the text has taken the memory, the list has none any more: its end would give it back (L_(end_) in list.h)
        Some(format!("({{ const CyS {t} = cy_decode_last({l}->data, CY_LEN({l}), {loc}); if (!cy_s_short({t}) && CY_S_PTR({t}) == (const char*){l}->data) CY_SET_CAP({l}, 0); {t}; }})"))
    }
    /// Operations with a list that they only look at
    pub fn view_op(&mut self, n: &str, v: &[TE], loc: &str) -> Option<String> {
        let mut pre = String::new();
        match n {
            "list.append" | "list.reserve" if self.fills_own(&v[0]) => {
                let f = format!("{}_{}", self.tname(v[0].ty), if n == "list.append" { "add" } else { "spare" });
                Some(self.seq_all(v, |_, x| format!("{f}({}, {})", x[0], x[1])))
            }
            "list.extend" => self.extend_with(&v[0], &v[1]),
            // s.encode()[a:b].decode(): a part of the text, given by bytes
            "bytes.decode" if self.part_of_text(&v[0]).is_some() => {
                let (s, p) = self.part_of_text(&v[0]).unwrap();
                let zero = te(TX::Int(0), INT, v[0].sp);
                let has = p[0].is_some() as u8 | (p[1].is_some() as u8) << 1;
                let (s, a, b) = (self.ex(s), self.ex(p[0].as_deref().unwrap_or(&zero)), self.ex(p[1].as_deref().unwrap_or(&zero)));
                Some(format!("({{ const CyS t_ = {s}; i64 a_; const i64 n_ = cy_slice1(cy_s_size(t_), {a}, {b}, {has}, &a_); cy_str_part(t_, a_, n_, {loc}); }})"))
            }
            "bytes.decode" if matches!(v[0].k, TX::Slice(..)) => {
                let w = self.list_view(&mut pre, &v[0])?;
                Some(format!("({{ {pre}cy_bytes_decode({w}, {loc}); }})"))
            }
            // functions of their own get another header for the same elements: the one of the variable can stay in registers
            "bytes.decode" if self.own_list(&v[0]).is_some() => Some(format!("({{ {}cy_bytes_decode(&w_, {loc}); }})", self.look(&v[0]))),
            "str.join" if self.own_list(&v[1]).is_some() && self.eff(&v[0]) == 0 => Some(format!("({{ {}cy_str_join({}, &w_); }})", self.look(&v[1]), self.ex(&v[0]))),
            // len(s.encode()): the number of bytes
            "len" if matches!(v[0].k, TX::Op("str.encode", _)) => {
                let TX::Op(_, s) = &v[0].k else { unreachable!() };
                Some(format!("cy_s_size({})", self.ex(&s[0])))
            }
            // float(f"{m}e{k}"): m times the k-th power of ten, the nearest float
            "float.parse" if self.scaled(&v[0]).is_some() => {
                let (m, k) = self.scaled(&v[0]).unwrap();
                let signed = matches!(self.k(m.ty), TyK::Int(t) if t.signed());
                Some(self.seq(&[m, k], |_, x| if signed { format!("({{ const i64 m_ = {}; cy_scaled(m_ < 0 ? 0 - (u64)m_ : (u64)m_, m_ < 0, {}); }})", x[0], x[1]) } else { format!("cy_scaled({}, false, {})", x[0], x[1]) }))
            }
            // float(d[a:b]) of bytes: nobody keeps the text
            "int.parse" | "float.parse" if matches!(v[0].k, TX::Op("bytes.decode", _)) && v[1..].iter().all(|x| const_val(x).is_some()) => {
                let TX::Op(_, b) = &v[0].k else { unreachable!() };
                let w = match self.list_view(&mut pre, &b[0]) {
                    Some(w) => w,
                    None => {
                        let (x, t, ct) = (self.ex(&b[0]), self.tmp(), self.cty(b[0].ty));
                        write!(pre, "{ct} const {t} = {x}; ").unwrap();
                        t
                    }
                };
                let base = v.get(1).map(|x| self.ex(x));
                let text = format!("cy_number_view(({w})->data, CY_LEN({w}), {}, {loc})", base.as_deref().unwrap_or("-1"));
                Some(match base {
                    Some(_) if v.get(1).and_then(const_val) == Some(10) => format!("({{ {pre}const CyListU8* const w_ = {w}; bg_bytes_int(w_->data, CY_LEN(w_), {loc}); }})"),
                    Some(b) => format!("({{ {pre}cy_parse_int({text}, {b}, {loc}); }})"),
                    None => format!("({{ {pre}cy_parse_float({text}, {loc}); }})"),
                })
            }
            "file.write_bytes" => {
                let f = self.ex(&v[0]);
                let p = self.tmp();
                write!(pre, "CyFile* const {p} = {f}; ").unwrap();
                let w = self.list_view(&mut pre, &v[1])?;
                Some(format!("({{ {pre}cy_file_write_bytes({p}, {w}, {loc}); }})"))
            }
            _ => None,
        }
    }
    /// out += b"...", out += str(n).encode(), out += data[a:b], out += [x]
    fn extend_with(&mut self, xs: &TE, ys: &TE) -> Option<String> {
        if let Some(x) = self.loose_extend(xs, ys) {
            return Some(x);
        }
        let mut pre = String::new();
        let (l, t) = (self.ex(xs), self.tname(xs.ty));
        let one = match &ys.k {
            _ if self.is_ready(ys) => None,
            TX::Bytes(b) if b.len() == 1 => Some(b[0].to_string()),
            TX::List(x) if x.len() == 1 && self.home_of(ys).is_none() && self.eff(&x[0]) < 2 && self.eff(xs) == 0 => Some(self.ex(&x[0])),
            _ => None,
        };
        let own = self.fills_own(xs);
        if let Some(x) = one {
            return Some(format!("{t}_{}({l}, {x})", if own { "add" } else { "push" }));
        }
        let mut place = l.clone();
        if self.eff(xs) > 0 {
            place = self.tmp();
            write!(pre, "{t}* const {place} = {l}; ").unwrap();
        }
        // out += f"{x},{y}".encode(): written into the list itself, when it is known how long the text is at most
        if let TX::Op("str.encode", s) = &ys.k {
            if let Some(most) = self.built_size(&s[0]).filter(|n| *n <= MAX_PIECE) {
                let (b, room, most) = (self.tmp(), if own { "widen_" } else { "grow_" }, most + 16);
                write!(pre, "if (CY_UNLIKELY(CY_CAP({place}) - CY_LEN({place}) < {most})) {t}_{room}({place}, CY_LEN({place}) + {most}, NULL); CySB {b}; {b}.p = (char*){place}->data + CY_LEN({place}); {b}.len = 0; {b}.cap = (i64)1 << 40; ").unwrap();
                self.piece(&mut pre, &format!("&{b}"), &s[0]);
                return Some(format!("({{ {pre}CY_SET_LEN({place}, CY_LEN({place}) + {b}.len); }})"));
            }
        }
        // out += [a, b, c]: the elements, room for all of them, and one store for each
        if let (TX::List(v), TyK::List(et)) = (&ys.k, self.k(ys.ty)) {
            if (2..=8).contains(&v.len()) && self.home_of(ys).is_none() && !matches!(self.k(et), TyK::Unit | TyK::Never) && v.iter().all(|x| self.eff(x) < 2) {
                let (ec, k, n) = (self.cty(et), self.tmp(), v.len());
                let (mut stores, room) = (String::new(), if own { "widen_" } else { "grow_" });
                for (i, x) in v.iter().enumerate() {
                    let (x, y) = (self.ex(x), self.tmp());
                    write!(pre, "const {ec} {y} = {x}; ").unwrap();
                    write!(stores, "{place}->data[{k} + {i}] = {y}; ").unwrap();
                }
                return Some(format!("({{ {pre}const i64 {k} = CY_LEN({place}); if (CY_UNLIKELY({k} + {n} > CY_CAP({place}))) {t}_{room}({place}, {k} + {n}, NULL); {stores}CY_SET_LEN({place}, {k} + {n}); }})"));
            }
        }
        // out += text.encode(): a short text is two words, and where there is room for both they are stored as they are
        if let TX::Op("str.encode", s) = &ys.k {
            if !self.is_built(&s[0]) {
                let (x, y) = (self.ex(&s[0]), self.tmp());
                write!(pre, "const CyS {y} = {x}; ").unwrap();
                let long = if own { format!("{t}_add_raw({place}, (const u8*)CY_S_DATA({y}), cy_s_size({y}))") } else { format!("{t}_append_raw({place}, (const u8*)CY_S_DATA({y}), cy_s_size({y}))") };
                return Some(format!("({{ {pre}if (!BG_ADD_SHORT({place}, {y})) {long}; }})"));
            }
        }
        let w = self.list_view(&mut pre, ys)?;
        Some(if own { format!("({{ {pre}{t}_add_raw({place}, ({w})->data, CY_LEN({w})); }})") } else { format!("({{ {pre}{t}_extend({place}, {w}); }})") })
    }

    /// So many bytes at most has a text that is put together out of numbers and constants, whose evaluation changes nothing. What the functions
    /// for them take as room counts, not only what they need.
    fn built_size(&self, e: &TE) -> Option<i64> {
        let number = |v: &TE| match self.k(v.ty) {
            _ if self.eff(v) >= 2 => None,
            TyK::Int(_) => Some(32),
            TyK::F64 | TyK::F32 => Some(48),
            TyK::Bool => Some(8),
            _ => None,
        };
        match &e.k {
            TX::Str(l) => Some(l.len() as i64),
            TX::Bin(BinOp::Add, a, b) if self.c.t.sh(e.ty) == STR => Some(self.built_size(a)? + self.built_size(b)?),
            TX::Cond(c, a, b) if self.eff(c) < 2 => Some(self.built_size(a)?.max(self.built_size(b)?)),
            TX::Op("chr", v) if self.eff(&v[0]) < 2 => Some(4),
            TX::FStr(p) => p.iter().map(|x| match x {
                FP::Lit(l) => Some(l.len() as i64),
                FP::Val(v, false, None) if self.c.t.sh(v.ty) == STR => self.built_size(v),
                FP::Val(v, _, None) => number(v),
                FP::Val(v, false, Some(s)) => {
                    // {n:04x}, {n:5}
                    let (TX::FStr(l), TyK::Int(_)) = (&s.k, self.k(v.ty)) else { return None };
                    let [FP::Lit(l)] = &l[..] else { return None };
                    let width = l.trim_end_matches(['d', 'x', 'X']);
                    let width: i64 = if width.is_empty() { 0 } else { width.parse().ok().filter(|w| *w < 100 && width.bytes().all(|b| b.is_ascii_digit()))? };
                    Some(number(v)?.max(width + 10))
                }
                _ => None,
            }).sum(),
            _ => self.shown(e).and_then(|(x, repr)| if repr || self.c.t.sh(x.ty) != STR { number(x) } else { self.built_size(x) }),
        }
    }
    /// The text and the bounds of `s.encode()[a:b]`
    fn part_of_text<'a>(&self, e: &'a TE) -> Option<(&'a TE, &'a [Option<Box<TE>>; 3])> {
        let TX::Slice(b, p) = &e.k else { return None };
        let TX::Op("str.encode", s) = &b.k else { return None };
        let simple = |x: &TE| self.eff(x) < 2;
        (p[2].is_none() && !self.is_built(&s[0]) && simple(&s[0]) && p[..2].iter().flatten().all(|x| simple(x))).then_some((&s[0], p))
    }
    /// The numbers m and k of `f"{m}e{k}"`
    fn scaled<'a>(&self, e: &'a TE) -> Option<(&'a TE, &'a TE)> {
        let TX::FStr(p) = &e.k else { return None };
        // an empty part may stand in front or behind
        let p: Vec<&FP> = p.iter().filter(|x| !matches!(x, FP::Lit(l) if l.is_empty())).collect();
        match p[..] {
            [FP::Val(m, false, None), FP::Lit(l), FP::Val(k, false, None)] if (l == "e" || l == "E") && self.is_int(m.ty) && self.is_int(k.ty) => Some((m, k)),
            _ => None,
        }
    }
    fn is_int(&self, t: Ty) -> bool { matches!(self.k(t), TyK::Int(_)) }

    /// `data[a:b] == b"..."`, for numbers as elements, whose comparison runs no code of the program
    pub fn view_eq(&mut self, a: &TE, b: &TE) -> Option<String> {
        let TyK::List(t) = self.k(a.ty) else { return None };
        // what b does must not change the part of a list that a stands for
        if !matches!(self.k(t), TyK::Int(_) | TyK::Bool) || self.c.t.sh(a.ty) != self.c.t.sh(b.ty) || self.eff(b) == 2 {
            return None;
        }
        let mut pre = String::new();
        // with the bytes of a text
        for (a, b) in [(a, b), (b, a)] {
            if let TX::Op("str.encode", s) = &b.k {
                if self.eff(&s[0]) == 0 && !self.is_built(&s[0]) {
                    let w = self.list_view(&mut pre, a).unwrap_or_else(|| self.ex(a));
                    let s = self.ex(&s[0]);
                    return Some(format!("({{ {pre}const CyListU8* const w_ = (const CyListU8*)({w}); bg_bytes_eq(w_->data, CY_LEN(w_), {s}); }})"));
                }
            }
        }
        let mut one = |g: &mut Self, e: &TE| g.list_view(&mut pre, e).map(|w| (w, true)).unwrap_or_else(|| {
            let (x, t, ct) = (g.ex(e), g.tmp(), g.cty(e.ty));
            write!(pre, "{ct} const {t} = {x}; ").unwrap();
            (t, false)
        });
        let ((x, p), (y, q)) = (one(self, a), one(self, b));
        if !p && !q {
            return None;
        }
        let eq = self.eq_text(a.ty, &format!("({x})"), &format!("({y})"));
        Some(format!("({{ {pre}{eq}; }})"))
    }

    // ---------------------------------------------------------------- before the analysis

    /// Undoes what the checker had to do for the general case: `x += y` that takes `x` aside, in case `y` assigns to it, and a comprehension
    /// that is made in a variable of its own, where the assigned variable can take that part.
    pub fn simplify_lists(&mut self) {
        for i in 0..self.c.insts.len() {
            let mut body = std::mem::take(&mut self.c.insts[i].body);
            straighten(&self.c.t, &mut body.stmts);
            if body.locals.iter().any(|l| l.name.starts_with('$')) {
                let mut uses = vec![0u32; body.locals.len()];
                stmts::deep(&body.stmts, &mut |e| if let TX::Local(l) = e.k { uses[l as usize] += 1 }, &mut |_| {});
                let tries = stmts::has_try(&body.stmts);
                self.simplify(&mut body.stmts, &Vars { locals: &body.locals, uses, tries, gen: self.c.insts[i].is_gen });
            }
            self.c.insts[i].body = body;
        }
    }
    fn simplify(&self, b: &mut Vec<TS>, f: &Vars) {
        let mut k = 0;
        while k < b.len() {
            if self.is_extend(&b[k..], f) {
                let SX::Set(_, y) = b.remove(k + 1).k else { unreachable!() };
                let SX::Set(_, x) = b.remove(k).k else { unreachable!() };
                b.remove(k + 1);
                let SX::Expr(TE { k: TX::Op(_, v), .. }) = &mut b[k].k else { unreachable!() };
                *v = vec![x, y];
            } else if let Some((l, c)) = self.filled_for(&b[k], f) {
                let SX::Set(_, TE { k: TX::Block(mut s, _), .. }) = std::mem::replace(&mut b[k].k, SX::Break) else { unreachable!() };
                each_block(&mut s, &mut |e| if matches!(e.k, TX::Local(x) if x == c) { e.k = l.clone(); });
                b[k].k = SX::Block(s);
            }
            match &mut b[k].k {
                SX::If(_, x, y) | SX::While(_, x, y) | SX::For(_, x, y) => { self.simplify(x, f); self.simplify(y, f); }
                SX::Arms(v) => v.iter_mut().for_each(|a| self.simplify(&mut a.body, f)),
                SX::Try { body, handlers, orelse, finally } => {
                    self.simplify(body, f);
                    handlers.iter_mut().for_each(|h| self.simplify(&mut h.body, f));
                    self.simplify(orelse, f);
                    self.simplify(finally, f);
                }
                SX::Block(x) => self.simplify(x, f),
                _ => {}
            }
            k += 1;
        }
    }
    /// t = x; u = y; t.extend(u); x = t
    fn is_extend(&self, b: &[TS], f: &Vars) -> bool {
        let [TS { k: SX::Set(t, x), .. }, TS { k: SX::Set(u, y), .. }, TS { k: SX::Expr(TE { k: TX::Op("list.extend", v), .. }), .. }, TS { k: SX::Set(x2, t2), .. }, ..] = b else { return false };
        let (Some(t), Some(u), [a, b]) = (f.temp(t), f.temp(u), &v[..]) else { return false };
        let is = |e: &TE, l: LocalId| matches!(e.k, TX::Local(x) if x == l);
        if !is(a, t) || !is(b, u) || !is(t2, t) || f.uses[t as usize] != 3 || f.uses[u as usize] != 2 || self.c.t.sh(x.ty) != self.c.t.sh(a.ty) {
            return false;
        }
        // only this function assigns to x, and y does not
        let mut set = false;
        match (&x.k, &x2.k) {
            (TX::Local(l), TX::Local(m)) if l == m && f.locals[*l as usize].store == Store::Plain => stmts::each_expr(y, &mut |e| set |= matches!(e.k, TX::Walrus(w, _) if w == *l)),
            (TX::Global { id: l, checked: false }, TX::Global { id: m, .. }) if l == m && self.private_global(*l) => {
                stmts::each_expr(y, &mut |e| set |= matches!(e.k, TX::WalrusGlobal(w, _) if w == *l))
            }
            _ => return false,
        }
        !set
    }
    /// `v = [... for ... if ...]`: v and the variable of the comprehension, when v can take its part. Without a condition the length of the list is
    /// known in advance, which sites.rs makes use of.
    fn filled_for(&self, s: &TS, f: &Vars) -> Option<(TX, LocalId)> {
        let SX::Set(p, TE { k: TX::Block(b, r), ty: from, .. }) = &s.k else { return None };
        let (me, c) = (var_of(p)?, f.temp(r)?);
        let [TS { k: SX::Set(q, TE { k: TX::List(x), .. }), .. }, TS { k: SX::For(_, body, _), .. }] = &b[..] else { return None };
        let plain = if me.0 { self.private_global(me.1) } else { f.locals[me.1 as usize].store == Store::Plain };
        if f.tries || f.gen || !plain || self.c.t.sh(p.ty) != self.c.t.sh(*from) || !x.is_empty() || !matches!(q.k, TX::Local(q) if q == c) || matches!(body[..], [TS { k: SX::Expr(_), .. }]) {
            return None;
        }
        // nothing else may use the variable of the comprehension, and nothing in it the old value of v
        let mut inside = 0;
        let mut other = false;
        stmts::deep(b, &mut |e| {
            other |= uses(e, me);
            inside += matches!(e.k, TX::Local(x) if x == c) as u32;
        }, &mut |_| {});
        (!other && inside + 1 == f.uses[c as usize]).then(|| (p.k.clone(), c))
    }
}

struct Vars<'a> {
    locals: &'a [Local],
    uses: Vec<u32>,
    tries: bool,
    gen: bool,
}
impl Vars<'_> {
    /// A variable of the checker
    fn temp(&self, e: &TE) -> Option<LocalId> {
        let TX::Local(l) = e.k else { return None };
        let v = &self.locals[l as usize];
        (v.name.starts_with('$') && v.store == Store::Plain && !v.flag).then_some(l)
    }
}
pub fn var_of(e: &TE) -> Option<Var> {
    match e.k {
        TX::Local(l) => Some((false, l)),
        TX::Global { id, .. } => Some((true, id)),
        _ => None,
    }
}
fn c_name((global, i): Var) -> String {
    format!("{}{i}", if global { "g" } else { "v" })
}
/// The memory on the stack and how many elements it has room for, as arguments
fn first(v: Var, room: i64) -> String {
    if room == LEARNED { return format!("(void*)(first_{0} + 1), n_{0}", c_name(v)); }
    if room <= 0 { "NULL, 0".into() } else { format!("first_{}.e, {room}", c_name(v)) }
}
/// Is this expression the variable, or an assignment to it?
fn uses(e: &TE, v: Var) -> bool {
    match e.k {
        TX::Local(l) | TX::Walrus(l, _) => v == (false, l),
        TX::Global { id, .. } | TX::WalrusGlobal(id, _) => v == (true, id),
        _ => false,
    }
}
fn mentions(e: &TE, v: Var) -> bool {
    let mut r = false;
    stmts::each_expr(e, &mut |x| r |= uses(x, v));
    r
}

/// `if c: continue` in front of the last statements of a round is `if not c:` around them, when they are simple ones; and of a pair that is made only to
/// take one part of it, only that part is left: `len([x for x in xs if c])` is counted by a loop with both. Then the passes that look for sums find them.
fn straighten(t: &Types, b: &mut [TS]) {
    each_block(b, &mut |e| {
        let TX::TupleGet(x, k) = &e.k else { return };
        let (TX::Tuple(v), k) = (&x.k, *k as usize) else { return };
        if v.iter().all(|x| matches!(x.k, TX::Local(_) | TX::Int(_) | TX::Float(_) | TX::Bool(_))) && t.sh(v[k].ty) == t.sh(e.ty) {
            *e = v[k].clone();
        }
    });
    fn simple(b: &[TS]) -> bool {
        let ok = std::cell::Cell::new(true);
        stmts::deep(b, &mut |e| if matches!(e.k, TX::Call(..) | TX::CallItem(..) | TX::CallVirt(..) | TX::CallFn(..) | TX::Block(..)) { ok.set(false) },
            &mut |s| if !matches!(s.k, SX::Set(..) | SX::Aug(..) | SX::Expr(_) | SX::If(..) | SX::Continue) { ok.set(false) });
        ok.get()
    }
    each_statement(b, &mut |s| {
        let (SX::For(_, b, _) | SX::While(_, b, _)) = &mut s.k else { return };
        if b.len() > 12 {
            return;
        }
        for k in (0..b.len().saturating_sub(1)).rev() {
            if matches!(&b[k].k, SX::If(_, a, no) if no.is_empty() && matches!(a[..], [TS { k: SX::Continue, .. }])) && simple(&b[k + 1..]) {
                let rest = b.split_off(k + 1);
                let SX::If(c, ..) = std::mem::replace(&mut b[k].k, SX::Break) else { unreachable!() };
                let c = match c.k {
                    TX::Not(x) => *x,
                    _ => TE { ty: c.ty, sp: c.sp, k: TX::Not(Box::new(c)) },
                };
                b[k].k = SX::If(c, rest, vec![]);
            }
        }
    });
}
