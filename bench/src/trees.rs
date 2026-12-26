struct T { l: Option<Box<T>>, r: Option<Box<T>> }
fn make(d: i32) -> Box<T> { if d == 0 { Box::new(T { l: None, r: None }) } else { Box::new(T { l: Some(make(d - 1)), r: Some(make(d - 1)) }) } }
fn check(t: &T) -> i64 { match (&t.l, &t.r) { (Some(l), Some(r)) => 1 + check(l) + check(r), _ => 1 } }
fn main() { let n = 18; println!("stretch {}", check(&make(n + 1))); let long = make(n); let mut d = 4; while d <= n { let it = 1 << (n - d + 4); let mut c = 0; for _ in 0..it { c += check(&make(d)); } println!("{} {} {}", it, d, c); d += 4; } println!("long {}", check(&long)); }
