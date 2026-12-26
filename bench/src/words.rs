use std::collections::HashMap;
fn main() { let mut seed: i64 = 42; let mut m: HashMap<String, i64> = HashMap::new();
 for _ in 0..5000000 { seed = (seed * 1103515245 + 12345) % 2147483648; let w = format!("w{}", seed % 50000); *m.entry(w).or_insert(0) += 1; }
 let mut v: Vec<_> = m.iter().collect(); v.sort_by(|a, b| b.1.cmp(a.1).then(a.0.cmp(b.0))); println!("{} {}", m.len(), format!("[{}]", v[..3].iter().map(|x| format!("('{}', {})", x.0, x.1)).collect::<Vec<_>>().join(", "))); }
