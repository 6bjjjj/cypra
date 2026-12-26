// string_builder, safe Rust: lines made with format! into a Vec<String> and joined, then split into &str pieces,
// parsed with str::parse and counted in HashMap; replace, to_uppercase and matches for the bulk work.
use std::collections::HashMap;

const FIRST: [&str; 16] = [
    "Ali", "Sara", "Omar", "Noor", "Zaid", "Huda", "Karim", "Layla", "Yusuf", "Mariam", "Hassan", "Fatima", "Ahmed", "Zainab", "Mustafa",
    "Rana",
];
const LAST: [&str; 12] = ["Haddad", "Najjar", "Khalil", "Saleh", "Mansour", "Jaber", "Aziz", "Rahman", "Obeidi", "Jubouri", "Tamimi", "Dulaimi"];
const CITIES: [&str; 16] = [
    "Baghdad", "Basra", "Mosul", "Erbil", "Najaf", "Karbala", "Kirkuk", "Sulaymaniyah", "Nasiriyah", "Amarah", "Ramadi", "Fallujah",
    "Hillah", "Kut", "Duhok", "Samarra",
];
const TAGS: [&str; 8] = ["new", "vip", "late", "gift", "cash", "card", "online", "local"];

/// Park and Miller's minimal standard generator: the same numbers in every language.
struct Random {
    state: i64,
}

impl Random {
    fn new(seed: i64) -> Self {
        Random { state: seed }
    }
    fn below(&mut self, n: usize) -> usize {
        self.state = self.state * 48271 % 2147483647;
        (self.state % n as i64) as usize
    }
}

fn make_text(n: usize, seed: i64) -> String {
    let mut rng = Random::new(seed);
    let rows: Vec<String> = (0..n)
        .map(|i| {
            let first = FIRST[rng.below(FIRST.len())];
            let last = LAST[rng.below(LAST.len())];
            let city = CITIES[rng.below(CITIES.len())];
            let age = 18 + rng.below(60);
            let cents = rng.below(10_000_000);
            let count = 1 + rng.below(3);
            let tags: Vec<&str> = (0..count).map(|_| TAGS[rng.below(TAGS.len())]).collect();
            format!("{:07};{} {};{};{};{:.2};{}", i, first, last, city, age, cents as f64 / 100.0, tags.join(" "))
        })
        .collect();
    rows.join("\n")
}

fn main() {
    let text = make_text(800_000, 11);
    let lines: Vec<&str> = text.split('\n').collect();
    let newlines = text.matches('\n').count();
    println!("characters={} lines={} newlines={}", text.len(), lines.len(), newlines);

    let mut total = 0.0f64;
    let mut ages: i64 = 0;
    let mut number_sum: i64 = 0;
    let mut per_city: HashMap<&str, i64> = HashMap::new();
    let mut per_tag: HashMap<&str, i64> = HashMap::new();
    let mut longest = "";
    for line in &lines {
        let fields: Vec<&str> = line.split(';').collect();
        total += fields[4].parse::<f64>().unwrap();
        ages += fields[3].parse::<i64>().unwrap();
        *per_city.entry(fields[2]).or_insert(0) += 1;
        for tag in fields[5].split(' ') {
            *per_tag.entry(tag).or_insert(0) += 1;
        }
        if fields[1].len() > longest.len() {
            longest = fields[1];
        }
        number_sum += fields[0].parse::<i64>().unwrap();
    }
    println!(
        "total={:.2} mean_age={:.4} longest={} number_sum={}",
        total,
        ages as f64 / lines.len() as f64,
        longest,
        number_sum
    );

    let words: Vec<&str> = text.split_whitespace().collect();
    let initials: String = words.iter().map(|w| w.chars().next().unwrap()).collect();
    println!(
        "words={} initials={} A={} digits={}",
        words.len(),
        initials.len(),
        initials.matches('A').count(),
        initials.chars().filter(|c| c.is_ascii_digit()).count()
    );

    let csv = text.replace(';', ",");
    let upper = csv.to_uppercase();
    println!("commas={} BAGHDAD={} VIP={}", csv.matches(',').count(), upper.matches("BAGHDAD").count(), upper.matches("VIP").count());

    let mut cities: Vec<(&str, i64)> = per_city.into_iter().collect();
    cities.sort();
    println!("{}", cities.iter().map(|(city, n)| format!("{:<14}{:>8}", city, n)).collect::<Vec<_>>().join("\n"));
    let mut tags: Vec<(&str, i64)> = per_tag.into_iter().collect();
    tags.sort();
    println!("{}", tags.iter().map(|(tag, n)| format!("{}={}", tag, n)).collect::<Vec<_>>().join(", "));
}
