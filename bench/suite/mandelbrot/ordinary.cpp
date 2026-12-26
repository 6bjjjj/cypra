// Mandelbrot set on [-1.5, 0.5] x [-1, 1], 50 iterations, eight pixels packed into each byte as in a PBM image.
// Instead of writing the image the program prints the number of points inside and a checksum of the bytes.
#include <cstdint>
#include <cstdio>

namespace {

constexpr int kSize = 3500;
constexpr int kMaxIter = 50;

struct Result {
    long long inside = 0;
    std::uint32_t checksum = 0;
};

Result mandelbrot(int size) {
    Result res;
    for (int y = 0; y < size; ++y) {
        const double ci = 2.0 * y / size - 1.0;
        unsigned bits = 0;
        int nbits = 0;
        for (int x = 0; x < size; ++x) {
            const double cr = 2.0 * x / size - 1.5;
            double zr = 0.0, zi = 0.0, tr = 0.0, ti = 0.0;
            for (int i = 0; i < kMaxIter; ++i) {
                zi = 2.0 * zr * zi + ci;
                zr = tr - ti + cr;
                tr = zr * zr;
                ti = zi * zi;
                if (tr + ti > 4.0) break;
            }
            bits <<= 1;
            if (tr + ti <= 4.0) {
                bits |= 1;
                ++res.inside;
            }
            ++nbits;
            if (nbits == 8 || x == size - 1) {
                bits <<= 8 - nbits;
                res.checksum = res.checksum * 31 + bits;
                bits = 0;
                nbits = 0;
            }
        }
    }
    return res;
}

}  // namespace

int main() {
    const Result res = mandelbrot(kSize);
    std::printf("%dx%d: %lld points inside\n", kSize, kSize, res.inside);
    std::printf("checksum %u\n", res.checksum);
}
