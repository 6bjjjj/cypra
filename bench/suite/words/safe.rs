// words: how often each word of a large text occurs (safe Rust, standard library only).
// The text is shakespeare.txt repeated REPEAT times. It is lower-cased and split at whitespace; the program counts every
// word and prints the number of distinct words, the number of words and the 20 most frequent words (equal counts in
// alphabetical order).
use std::collections::HashMap;
use std::fs;

const REPEAT: usize = 60;

fn main() {
    let piece = fs::read_to_string("shakespeare.txt").expect("cannot read shakespeare.txt");
    let text = piece.repeat(REPEAT).to_lowercase();
    let mut counts: HashMap<&str, u64> = HashMap::new();
    for word in text.split_whitespace() {
        *counts.entry(word).or_insert(0) += 1;
    }
    let total: u64 = counts.values().sum();
    let mut items: Vec<(&str, u64)> = counts.into_iter().collect();
    items.sort_unstable_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(b.0))); // the words are unique keys
    println!("{} distinct words, {} words", items.len(), total);
    for (word, n) in items.iter().take(20) {
        println!("{:8} {}", n, word);
    }
}
