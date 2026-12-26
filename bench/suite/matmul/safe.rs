// matmul, safe Rust: the plain triple loop over flat Vec<f64>, n = 400, as in the Cypra program; rows as slices, so the
// innermost loop is a zip of two rows.

fn matmul(a: &[f64], b: &[f64], n: usize) -> Vec<f64> {
    let mut c = vec![0.0; n * n];
    for (i, c_row) in c.chunks_exact_mut(n).enumerate() {
        for (k, b_row) in b.chunks_exact(n).enumerate() {
            let aik = a[i * n + k];
            for (cij, &bkj) in c_row.iter_mut().zip(b_row) {
                *cij += aik * bkj;
            }
        }
    }
    c
}

fn main() {
    let n = 400;
    let a: Vec<f64> = (0..n).flat_map(|i| (0..n).map(move |j| ((i * 7 + j * 3) % 11) as f64 - 5.0)).collect();
    let mut b: Vec<f64> = (0..n).flat_map(|i| (0..n).map(move |j| ((i * 2 + j * 5) % 13) as f64 - 6.0)).collect();
    let mut trace = 0.0;
    let mut corner = 0.0;
    for r in 0..200 {
        let c = matmul(&a, &b, n);
        trace += (0..n).map(|i| c[i * n + i]).sum::<f64>();
        corner += c[(r * 7919) % (n * n)];
        b = c.iter().map(|x| x.rem_euclid(7.0) - 3.0).collect();
    }
    let sum_b: f64 = b.iter().sum();
    println!("trace={:.1} corner={:.1} b0={:.1} sum_b={:.1}", trace, corner, b[0], sum_b);
}
