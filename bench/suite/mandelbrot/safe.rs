// Mandelbrot set on [-1.5, 0.5] x [-1, 1], 50 iterations, eight pixels packed into each byte as in a PBM image.
// Instead of writing the image the program prints the number of points inside and a checksum of the bytes.

const SIZE: usize = 3500;
const MAX_ITER: usize = 50;

/// Returns the number of points inside the set and the checksum of the packed rows.
fn mandelbrot(size: usize) -> (u64, u32) {
    let mut inside = 0;
    let mut checksum: u32 = 0;
    for y in 0..size {
        let ci = 2.0 * y as f64 / size as f64 - 1.0;
        let mut bits: u32 = 0;
        let mut nbits = 0;
        for x in 0..size {
            let cr = 2.0 * x as f64 / size as f64 - 1.5;
            let (mut zr, mut zi, mut tr, mut ti) = (0.0, 0.0, 0.0, 0.0);
            for _ in 0..MAX_ITER {
                zi = 2.0 * zr * zi + ci;
                zr = tr - ti + cr;
                tr = zr * zr;
                ti = zi * zi;
                if tr + ti > 4.0 {
                    break;
                }
            }
            bits <<= 1;
            if tr + ti <= 4.0 {
                bits |= 1;
                inside += 1;
            }
            nbits += 1;
            if nbits == 8 || x == size - 1 {
                bits <<= 8 - nbits;
                checksum = checksum.wrapping_mul(31).wrapping_add(bits);
                bits = 0;
                nbits = 0;
            }
        }
    }
    (inside, checksum)
}

fn main() {
    let (inside, checksum) = mandelbrot(SIZE);
    println!("{SIZE}x{SIZE}: {inside} points inside");
    println!("checksum {checksum}");
}
