// Spectral norm of the infinite matrix A(i, j) = 1 / ((i + j) * (i + j + 1) / 2 + i + 1), by the power method.
#include <cmath>
#include <cstdio>
#include <vector>

namespace {

constexpr int kN = 3000;

double eval_a(int i, int j) {
    return 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);
}

std::vector<double> times(const std::vector<double>& u) {
    const int n = static_cast<int>(u.size());
    std::vector<double> result(n);
    for (int i = 0; i < n; ++i) {
        double total = 0.0;
        for (int j = 0; j < n; ++j) {
            total += eval_a(i, j) * u[j];
        }
        result[i] = total;
    }
    return result;
}

std::vector<double> times_transposed(const std::vector<double>& u) {
    const int n = static_cast<int>(u.size());
    std::vector<double> result(n);
    for (int i = 0; i < n; ++i) {
        double total = 0.0;
        for (int j = 0; j < n; ++j) {
            total += eval_a(j, i) * u[j];
        }
        result[i] = total;
    }
    return result;
}

std::vector<double> times_ata(const std::vector<double>& u) {
    return times_transposed(times(u));
}

}  // namespace

int main() {
    std::vector<double> u(kN, 1.0);
    std::vector<double> v;
    for (int i = 0; i < 10; ++i) {
        v = times_ata(u);
        u = times_ata(v);
    }
    double vbv = 0.0, vv = 0.0;
    for (int i = 0; i < kN; ++i) {
        vbv += u[i] * v[i];
        vv += v[i] * v[i];
    }
    std::printf("%.9f\n", std::sqrt(vbv / vv));
}
