// Takeuchi function: nothing but calls and recursion, no memory, no floats.

fn tak(x: i64, y: i64, z: i64) -> i64 {
    if y < x {
        tak(tak(x - 1, y, z), tak(y - 1, z, x), tak(z - 1, x, y))
    } else {
        z
    }
}

fn main() {
    let mut total = 0;
    for n in 1..12 {
        let result = tak(3 * n, 2 * n, n);
        println!("tak({}, {}, {}) = {}", 3 * n, 2 * n, n, result);
        total += result;
    }
    println!("total {total}");
}
