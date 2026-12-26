// list_comprehensions, safe Rust: the same pipeline with iterators, collect, windows and chunks.

fn random_numbers(n: usize, mut seed: i64) -> Vec<i32> {
    (0..n)
        .map(|_| {
            seed = (seed * 1103515245 + 12345) % 2147483648;
            ((seed >> 8) % 1_000_000) as i32
        })
        .collect()
}

fn repr<T: std::fmt::Display>(xs: &[T], limit: usize) -> String {
    let parts: Vec<String> = xs.iter().take(limit).map(|x| x.to_string()).collect();
    format!("[{}]", parts.join(", "))
}

fn main() {
    let values = random_numbers(3_000_000, 2024);
    for step in 0..8i32 {
        let shifted: Vec<i32> = values.iter().map(|&v| (v * (2 * step + 3) + step) % 1_000_000).collect();
        let evens: Vec<i32> = shifted.iter().copied().filter(|v| v % 2 == 0).collect();
        let odds: Vec<i32> = shifted.iter().copied().filter(|v| v % 2 == 1).collect();
        let halves: Vec<i32> = evens.iter().map(|v| v / 2).collect();
        let square_sum: i64 = odds.iter().map(|&v| v as i64 * v as i64).sum();
        let scaled: Vec<f64> = shifted.iter().map(|&v| v as f64 / 1024.0).collect();
        let big: Vec<f64> = scaled.iter().copied().filter(|&x| x > 500.0).collect();
        let mean = big.iter().sum::<f64>() / big.len() as f64;
        let above = big.iter().filter(|&&x| x > mean).count();
        let steps: Vec<i32> = shifted.windows(2).map(|w| w[1] - w[0]).collect();
        let rises = steps.iter().filter(|&&d| d > 0).count();
        let jump = *steps.iter().max().unwrap();
        let hits: Vec<usize> = shifted
            .iter()
            .enumerate()
            .filter(|&(_, &v)| v % 99_991 == step)
            .map(|(i, _)| i)
            .collect();
        let rows: Vec<&[i32]> = shifted.chunks(1000).collect();
        let peaks: Vec<i32> = rows.iter().map(|row| *row.iter().max().unwrap()).collect();
        let flat: Vec<i32> = rows
            .iter()
            .flat_map(|row| row.iter().copied().filter(|v| v % 3 == 0))
            .collect();
        let small: Vec<i32> = halves.iter().copied().filter(|&h| h < 1000).collect();
        let peak_sum: i64 = peaks.iter().map(|&p| p as i64).sum();
        let small_sum: i64 = small.iter().map(|&s| s as i64).sum();
        println!(
            "step {}: evens={} odds={} square_sum={} big={} mean={:.6} above={}",
            step,
            evens.len(),
            odds.len(),
            square_sum,
            big.len(),
            mean,
            above
        );
        println!(
            "  rises={} jump={} hits={} first={} peaks={} flat={} small={} small_sum={}",
            rises,
            jump,
            hits.len(),
            repr(&hits, 3),
            peak_sum,
            flat.len(),
            small.len(),
            small_sum
        );
    }
}
