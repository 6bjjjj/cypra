// matmul, ordinary C++: the plain triple loop over flat std::vector<double>, n = 400, as in the Cypra program.
#include <cmath>
#include <format>
#include <iostream>
#include <numeric>
#include <vector>

std::vector<double> matmul(const std::vector<double>& a, const std::vector<double>& b, int n) {
    std::vector<double> c(n * n, 0.0);
    for (int i = 0; i < n; ++i) {
        for (int k = 0; k < n; ++k) {
            const double aik = a[i * n + k];
            for (int j = 0; j < n; ++j) c[i * n + j] += aik * b[k * n + j];
        }
    }
    return c;
}

int main() {
    const int n = 400;
    std::vector<double> a(n * n), b(n * n);
    for (int i = 0; i < n; ++i) {
        for (int j = 0; j < n; ++j) {
            a[i * n + j] = (i * 7 + j * 3) % 11 - 5;
            b[i * n + j] = (i * 2 + j * 5) % 13 - 6;
        }
    }
    double trace = 0.0, corner = 0.0;
    for (int r = 0; r < 200; ++r) {
        const std::vector<double> c = matmul(a, b, n);
        double diagonal = 0.0;
        for (int i = 0; i < n; ++i) diagonal += c[i * n + i];
        trace += diagonal;
        corner += c[(r * 7919) % (n * n)];
        for (int i = 0; i < n * n; ++i) {
            double m = std::fmod(c[i], 7.0);  // Python's x % 7 for floats: the result has the sign of 7
            if (m < 0) m += 7.0;
            b[i] = m - 3;
        }
    }
    const double sum_b = std::accumulate(b.begin(), b.end(), 0.0);
    std::cout << std::format("trace={:.1f} corner={:.1f} b0={:.1f} sum_b={:.1f}\n", trace, corner, b[0], sum_b);
}
