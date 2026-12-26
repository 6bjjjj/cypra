// Sieve of Eratosthenes on a vector of booleans, then the smallest prime factor of every number and Euler's totient on vectors of integers.

fn primes_up_to(n: usize) -> Vec<usize> {
    let mut is_prime = vec![true; n + 1];
    is_prime[0] = false;
    is_prime[1] = false;
    let mut i = 2;
    while i * i <= n {
        if is_prime[i] {
            for j in (i * i..n + 1).step_by(i) {
                is_prime[j] = false;
            }
        }
        i += 1;
    }
    (0..=n).filter(|&i| is_prime[i]).collect()
}

fn smallest_factors(m: usize, primes: &[usize]) -> Vec<usize> {
    let mut smallest: Vec<usize> = (0..=m).collect();
    for &p in primes {
        if p * p > m {
            break;
        }
        for j in (p * p..m + 1).step_by(p) {
            if smallest[j] == j {
                smallest[j] = p;
            }
        }
    }
    smallest
}

fn totients(m: usize, smallest: &[usize]) -> Vec<u64> {
    let mut phi = vec![0u64; m + 1];
    phi[1] = 1;
    for k in 2..=m {
        let p = smallest[k];
        let rest = k / p;
        phi[k] = phi[rest] * if rest % p == 0 { p as u64 } else { p as u64 - 1 };
    }
    phi
}

fn main() {
    let n = 60_000_000;
    let primes = primes_up_to(n);
    let largest_gap = primes.windows(2).map(|w| w[1] - w[0]).max().unwrap();
    let twins = primes.windows(2).filter(|w| w[1] - w[0] == 2).count();
    let sum: usize = primes.iter().sum();
    println!(
        "primes up to {}: {}, largest {}, sum {}, largest gap {}, twin pairs {}",
        n,
        primes.len(),
        primes[primes.len() - 1],
        sum,
        largest_gap,
        twins
    );

    let m = 10_000_000;
    let smallest = smallest_factors(m, &primes);
    let phi = totients(m, &smallest);
    let smallest_sum: usize = smallest.iter().sum();
    println!("smallest factors up to {}: sum {}, of {}: {}, of {}: {}", m, smallest_sum, m, smallest[m], m - 1, smallest[m - 1]);
    let phi_sum: u64 = phi.iter().sum();
    println!("totients up to {}: sum {}, phi({}) = {}, phi({}) = {}", m, phi_sum, m, phi[m], m - 1, phi[m - 1]);
}
