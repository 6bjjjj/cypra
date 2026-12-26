// Counts the k-mers of a random DNA string in a hash map and prints the most frequent ones, for several k (like the k-nucleotide program).
use std::collections::HashMap;

/// The minimal standard generator of Park and Miller: every version of this program draws the same numbers.
struct Random {
    state: u64,
}

impl Random {
    fn new(seed: u64) -> Self {
        Random { state: seed }
    }

    fn next(&mut self) -> u64 {
        self.state = self.state * 48271 % 2147483647;
        self.state
    }
}

fn make_dna(length: usize, rng: &mut Random) -> String {
    let bases = b"AAACCGGTTT"; // A and T are more frequent than C and G
    (0..length).map(|_| bases[(rng.next() % 10) as usize] as char).collect()
}

fn count_kmers(dna: &str, k: usize) -> HashMap<&[u8], u32> {
    let mut counts = HashMap::new();
    for kmer in dna.as_bytes().windows(k) {
        *counts.entry(kmer).or_insert(0) += 1;
    }
    counts
}

fn main() {
    let mut rng = Random::new(7);
    let dna = make_dna(1_500_000, &mut rng);
    for k in [1, 2, 3, 4, 6, 8, 10] {
        let counts = count_kmers(&dna, k);
        let mut items: Vec<(&[u8], u32)> = counts.iter().map(|(&kmer, &n)| (kmer, n)).collect();
        items.sort_unstable_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(b.0))); // the k-mers are unique keys
        let top: Vec<String> = items
            .iter()
            .take(5)
            .map(|(kmer, n)| format!("{}={}", String::from_utf8_lossy(kmer), n))
            .collect();
        println!("k={}: {} distinct, {}", k, counts.len(), top.join(" "));
    }
}
