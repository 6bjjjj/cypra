// Sorts a million employee records by two keys (department, then salary from high to low; then name, then id),
// and three million floats by value.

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

struct Employee {
    id: u32,
    name: String,
    department: u32,
    salary: f64,
}

fn checksum(staff: &[Employee]) -> u64 {
    staff.iter().fold(0, |h, e| (h * 31 + e.id as u64) % 1_000_000_007)
}

fn main() {
    let mut rng = Random::new(42);
    let mut staff = Vec::with_capacity(1_000_000);
    for id in 0..1_000_000 {
        let name = format!("emp{:06}", rng.next() % 1_000_000);
        let department = (rng.next() % 100) as u32;
        let salary = rng.next() as f64 / 2147483647.0 * 100_000.0;
        staff.push(Employee { id, name, department, salary });
    }

    // Every key is unique (Park-Miller draws no number twice, and the id breaks ties of names), so an unstable sort gives
    // the same order as a stable one; std::sort in C++ is unstable too.
    staff.sort_unstable_by(|a, b| a.department.cmp(&b.department).then_with(|| b.salary.total_cmp(&a.salary)));
    let (first, last) = (&staff[0], &staff[staff.len() - 1]);
    println!(
        "by department: checksum {}, first {} {} {:.4}, last {} {} {:.4}",
        checksum(&staff),
        first.id,
        first.department,
        first.salary,
        last.id,
        last.department,
        last.salary
    );

    staff.sort_unstable_by(|a, b| a.name.cmp(&b.name).then_with(|| a.id.cmp(&b.id)));
    let (first, last) = (&staff[0], &staff[staff.len() - 1]);
    println!("by name: checksum {}, first {} {}, last {} {}", checksum(&staff), first.id, first.name, last.id, last.name);

    let mut values: Vec<f64> = (0..3_000_000).map(|_| rng.next() as f64 / 2147483647.0).collect();
    values.sort_unstable_by(f64::total_cmp);
    let n = values.len();
    println!(
        "floats: {:.9} {:.9} {:.9} {:.9} {:.9}",
        values[0],
        values[n / 4],
        values[n / 2],
        values[3 * n / 4],
        values[n - 1]
    );
}
