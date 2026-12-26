// dict_of_lists, safe Rust: records that borrow their names, groups in HashMap<key, Vec<...>> filled with the entry API,
// aggregation with iterators, sort_by and HashSet.
use std::collections::{HashMap, HashSet};

const CITIES: [&str; 16] = [
    "Baghdad", "Basra", "Mosul", "Erbil", "Najaf", "Karbala", "Kirkuk", "Sulaymaniyah", "Nasiriyah", "Amarah", "Ramadi", "Fallujah",
    "Hillah", "Kut", "Duhok", "Samarra",
];
const PRODUCTS: [&str; 16] = [
    "tea", "rice", "dates", "bread", "lamb", "chicken", "sugar", "flour", "oil", "beans", "lentils", "tomatoes", "onions", "yogurt",
    "cheese", "honey",
];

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

struct Sale<'a> {
    customer: &'a str,
    city: &'static str,
    product: &'static str,
    quantity: i64,
    cents: i64,
}

fn make_sales(customers: &[String], n: usize, seed: i64) -> Vec<Sale<'_>> {
    let mut rng = Random::new(seed);
    (0..n)
        .map(|_| {
            let customer = customers[rng.below(customers.len())].as_str();
            let city = CITIES[rng.below(CITIES.len())];
            let product = PRODUCTS[rng.below(PRODUCTS.len())];
            let quantity = 1 + rng.below(12) as i64;
            let cents = 25 + rng.below(4000) as i64;
            Sale { customer, city, product, quantity, cents }
        })
        .collect()
}

fn median(values: &[i64]) -> i64 {
    let mut ordered = values.to_vec();
    ordered.sort_unstable(); // equal integers cannot be told apart
    ordered[ordered.len() / 2]
}

fn main() {
    let customers: Vec<String> = (0..50_000).map(|i| format!("customer{:05}", i)).collect();
    let sales = make_sales(&customers, 3_000_000, 7);

    let mut by_customer: HashMap<&str, Vec<&Sale>> = HashMap::new();
    for sale in &sales {
        by_customer.entry(sale.customer).or_default().push(sale);
    }
    let mut by_city: HashMap<&str, Vec<i64>> = HashMap::new();
    for sale in &sales {
        by_city.entry(sale.city).or_default().push(sale.quantity * sale.cents);
    }
    let mut by_pair: HashMap<(&str, &str), Vec<i64>> = HashMap::new();
    for sale in &sales {
        by_pair.entry((sale.city, sale.product)).or_default().push(sale.quantity);
    }

    let mut ranking: Vec<(&str, i64)> = by_customer
        .iter()
        .map(|(&name, group)| (name, group.iter().map(|s| s.quantity * s.cents).sum()))
        .collect();
    ranking.sort_unstable_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(b.0))); // the names are unique keys
    for &(name, total) in ranking.iter().take(5) {
        let group = &by_customer[name];
        let mut bought: HashMap<&str, i64> = HashMap::new();
        for s in group {
            *bought.entry(s.product).or_insert(0) += s.quantity;
        }
        let favourite = bought.iter().min_by(|a, b| b.1.cmp(a.1).then(a.0.cmp(b.0))).unwrap().0;
        let cities: HashSet<&str> = group.iter().map(|s| s.city).collect();
        println!(
            "{}: {} purchases, {:.2} spent, {} cities, favourite {}",
            name,
            group.len(),
            total as f64 / 100.0,
            cities.len(),
            favourite
        );
    }
    let sizes: Vec<usize> = by_customer.values().map(|group| group.len()).collect();
    let complete = by_customer
        .values()
        .filter(|group| group.iter().map(|s| s.product).collect::<HashSet<&str>>().len() == PRODUCTS.len())
        .count();
    println!(
        "customers={} smallest={} largest={} bought_everything={}",
        by_customer.len(),
        sizes.iter().min().unwrap(),
        sizes.iter().max().unwrap(),
        complete
    );

    let mut city_names: Vec<&str> = by_city.keys().copied().collect();
    city_names.sort();
    for city in city_names {
        let amounts = &by_city[city];
        let total: i64 = amounts.iter().sum();
        println!(
            "{:<13}{:>8}{:>14.2}{:>9.2}{:>9.2}{:>9.2}",
            city,
            amounts.len(),
            total as f64 / 100.0,
            total as f64 / amounts.len() as f64 / 100.0,
            median(amounts) as f64 / 100.0,
            *amounts.iter().max().unwrap() as f64 / 100.0
        );
    }

    let totals: Vec<((&str, &str), i64)> = by_pair.iter().map(|(&pair, quantities)| (pair, quantities.iter().sum())).collect();
    let mut best = totals.clone();
    best.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let mut worst = totals;
    worst.sort_by(|a, b| a.1.cmp(&b.1).then(a.0.cmp(&b.0)));
    let show = |list: &[((&str, &str), i64)]| -> String {
        list.iter().take(3).map(|((city, product), q)| format!("{}/{}={}", city, product, q)).collect::<Vec<_>>().join(", ")
    };
    println!("best: {}", show(&best));
    println!("worst: {}", show(&worst));
}
