fn main() { let mut seed: i64 = 7; let mut xs: Vec<f64> = Vec::new(); for _ in 0..5000000 { seed = (seed * 1103515245 + 12345) % 2147483648; xs.push(seed as f64 / 2147483648.0); }
let mut ys = xs.clone(); ys.sort_by(|a, b| a.partial_cmp(b).unwrap());
let mut ps: Vec<(i64, f64)> = xs[..1000000].iter().map(|x| ((x * 1000.0) as i64, *x)).collect(); ps.sort_by(|a, b| a.0.cmp(&b.0).then((-a.1).partial_cmp(&(-b.1)).unwrap()));
println!("{:.9} {:.9} {:.9} {:.9}", ys[0], ys[2500000], ps[10].1, ps[ps.len() - 1].1); }
