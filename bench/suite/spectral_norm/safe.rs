// Spectral norm of the infinite matrix A(i, j) = 1 / ((i + j) * (i + j + 1) / 2 + i + 1), by the power method.

const N: usize = 3000;

fn eval_a(i: usize, j: usize) -> f64 {
    1.0 / ((i + j) * (i + j + 1) / 2 + i + 1) as f64
}

fn times(u: &[f64]) -> Vec<f64> {
    (0..u.len())
        .map(|i| u.iter().enumerate().map(|(j, &uj)| eval_a(i, j) * uj).sum())
        .collect()
}

fn times_transposed(u: &[f64]) -> Vec<f64> {
    (0..u.len())
        .map(|i| u.iter().enumerate().map(|(j, &uj)| eval_a(j, i) * uj).sum())
        .collect()
}

fn times_ata(u: &[f64]) -> Vec<f64> {
    times_transposed(&times(u))
}

fn main() {
    let mut u = vec![1.0; N];
    let mut v = Vec::new();
    for _ in 0..10 {
        v = times_ata(&u);
        u = times_ata(&v);
    }
    let vbv: f64 = u.iter().zip(&v).map(|(ui, vi)| ui * vi).sum();
    let vv: f64 = v.iter().map(|vi| vi * vi).sum();
    println!("{:.9}", (vbv / vv).sqrt());
}
