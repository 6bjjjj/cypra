// Takeuchi function: nothing but calls and recursion, no memory, no floats.
#include <cstdint>
#include <iostream>

std::int64_t tak(std::int64_t x, std::int64_t y, std::int64_t z) {
    if (y < x) {
        return tak(tak(x - 1, y, z), tak(y - 1, z, x), tak(z - 1, x, y));
    }
    return z;
}

int main() {
    std::int64_t total = 0;
    for (int n = 1; n < 12; ++n) {
        const std::int64_t result = tak(3 * n, 2 * n, n);
        std::cout << "tak(" << 3 * n << ", " << 2 * n << ", " << n << ") = " << result << '\n';
        total += result;
    }
    std::cout << "total " << total << '\n';
}
