// Fannkuch-redux: for every permutation of 0..n-1, count how often the front has to be reversed until 0 is in front.

const N: usize = 10;

/// Returns (checksum, maximum number of flips).
fn fannkuch(n: usize) -> (i32, i32) {
    let mut perm1: Vec<usize> = (0..n).collect();
    let mut perm = vec![0; n];
    let mut count = vec![0; n];
    let mut max_flips = 0;
    let mut checksum = 0;
    let mut perm_count = 0;
    let mut r = n;
    loop {
        while r != 1 {
            count[r - 1] = r;
            r -= 1;
        }
        perm.copy_from_slice(&perm1);
        let mut flips = 0;
        let mut k = perm[0];
        while k != 0 {
            perm[..=k].reverse();
            flips += 1;
            k = perm[0];
        }
        max_flips = max_flips.max(flips);
        checksum += if perm_count % 2 == 0 { flips } else { -flips };
        // next permutation: rotate the first r + 1 elements until count[r] runs out
        loop {
            if r == n {
                return (checksum, max_flips);
            }
            perm1[..=r].rotate_left(1);
            count[r] -= 1;
            if count[r] > 0 {
                break;
            }
            r += 1;
        }
        perm_count += 1;
    }
}

fn main() {
    let (checksum, max_flips) = fannkuch(N);
    println!("{checksum}");
    println!("Pfannkuchen({N}) = {max_flips}");
}
