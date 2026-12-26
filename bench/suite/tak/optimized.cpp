// Takeuchi function, tuned by hand. Same calls in the same order as the plain version, but:
//  - the test y < x of a call is made at the call site, so the ~2/3 of all calls that return z at once cost no call at all;
//  - the outer call tak(a, b, c) is a loop instead of a recursion;
//  - 32-bit arithmetic (every value is small), so no REX prefixes and smaller stack frames.
#include <cstdint>
#include <cstdio>

namespace {

__attribute__((noinline, hot)) int tak_slow(int x, int y, int z);

// tak(x, y, z) with the trivial case inlined at the call site.
__attribute__((always_inline)) inline int tak(int x, int y, int z) {
    return __builtin_expect(y < x, 1) ? tak_slow(x, y, z) : z;
}

// Precondition: y < x.
int tak_slow(int x, int y, int z) {
    for (;;) {
        const int a = tak(x - 1, y, z);
        const int b = tak(y - 1, z, x);
        const int c = tak(z - 1, x, y);
        if (!(b < a)) return c;
        x = a;
        y = b;
        z = c;
    }
}

}  // namespace

int main() {
    long long total = 0;
    for (int n = 1; n < 12; ++n) {
        const int result = tak(3 * n, 2 * n, n);
        std::printf("tak(%d, %d, %d) = %d\n", 3 * n, 2 * n, n, result);
        total += result;
    }
    std::printf("total %lld\n", total);
}
