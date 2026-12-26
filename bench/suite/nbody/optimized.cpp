// N-body, tuned by hand: the same arithmetic in the same order as the plain version (bit-identical results), vectorised with AVX-512.
//  - positions, velocities and masses live in registers as one vector per coordinate, lane b = body b (5 of 8 lanes used);
//  - the distances of all 10 pairs are computed at once in two vectors (one sqrt and one division instruction for each);
//  - each body then takes the pull of its 4 partners in ascending order (the order of the plain loop), partner p of body b in slot t
//    comes from a lane permutation, so x[p] - x[b] is exactly -(x[b] - x[p]) and every product and sum is the one of the scalar code;
//  - no memory traffic in the step loop at all.
// Built with -ffp-contract=off so that GCC does not fuse a*b+c, which would change the rounding (and the printed digits).
#include <immintrin.h>

#include <cmath>
#include <cstdio>

namespace {

constexpr double kPi = 3.141592653589793;
constexpr double kSolarMass = 4 * kPi * kPi;
constexpr double kDaysPerYear = 365.24;
constexpr int kSteps = 8'000'000;
constexpr int kBodies = 5;

struct System {
    alignas(64) double x[8], y[8], z[8], vx[8], vy[8], vz[8], mass[8];
};

System make_system() {
    static const double init[kBodies][7] = {
        {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0},
        {4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03,
         7.69901118419740425e-03, -6.90460016972063023e-05, 9.54791938424326609e-04},
        {8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726241080e-03,
         4.99852801234917238e-03, 2.30417297573763929e-05, 2.85885980666130812e-04},
        {1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03,
         2.37847173959480950e-03, -2.96589568540237556e-05, 4.36624404335156298e-05},
        {1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03,
         1.62824170038242295e-03, -9.51592254519715870e-05, 5.15138902046611451e-05},
    };
    System s{};
    for (int b = 0; b < kBodies; ++b) {
        s.x[b] = init[b][0];
        s.y[b] = init[b][1];
        s.z[b] = init[b][2];
        s.vx[b] = init[b][3] * kDaysPerYear;
        s.vy[b] = init[b][4] * kDaysPerYear;
        s.vz[b] = init[b][5] * kDaysPerYear;
        s.mass[b] = init[b][6] * kSolarMass;
    }
    return s;
}

void offset_momentum(System& s) {
    double px = 0.0, py = 0.0, pz = 0.0;
    for (int b = 0; b < kBodies; ++b) {
        px += s.vx[b] * s.mass[b];
        py += s.vy[b] * s.mass[b];
        pz += s.vz[b] * s.mass[b];
    }
    s.vx[0] = -px / kSolarMass;
    s.vy[0] = -py / kSolarMass;
    s.vz[0] = -pz / kSolarMass;
}

double energy(const System& s) {
    double e = 0.0;
    for (int i = 0; i < kBodies; ++i) {
        e += 0.5 * s.mass[i] * (s.vx[i] * s.vx[i] + s.vy[i] * s.vy[i] + s.vz[i] * s.vz[i]);
        for (int j = i + 1; j < kBodies; ++j) {
            const double dx = s.x[i] - s.x[j];
            const double dy = s.y[i] - s.y[j];
            const double dz = s.z[i] - s.z[j];
            e -= s.mass[i] * s.mass[j] / std::sqrt(dx * dx + dy * dy + dz * dz);
        }
    }
    return e;
}

void advance(System& s, double dt_scalar, int steps) {
    // Pairs (i, j), i < j, in the order of the plain loop: 8 in the first vector, 2 in the second (the rest repeat pair (0, 1)).
    const __m512i pi_a = _mm512_setr_epi64(0, 0, 0, 0, 1, 1, 1, 2);
    const __m512i pj_a = _mm512_setr_epi64(1, 2, 3, 4, 2, 3, 4, 3);
    const __m512i pi_b = _mm512_setr_epi64(2, 3, 0, 0, 0, 0, 0, 0);
    const __m512i pj_b = _mm512_setr_epi64(4, 4, 1, 1, 1, 1, 1, 1);
    // Slot t: the partner of body b (ascending, b itself skipped) and the index of the pair (b, partner) in [pairs a | pairs b].
    // Unused lanes 5..7 are their own partner (difference 0) and read the magnitude of pair 0, so they stay 0.
    const __m512i partner[4] = {
        _mm512_setr_epi64(1, 0, 0, 0, 0, 5, 6, 7),
        _mm512_setr_epi64(2, 2, 1, 1, 1, 5, 6, 7),
        _mm512_setr_epi64(3, 3, 3, 2, 2, 5, 6, 7),
        _mm512_setr_epi64(4, 4, 4, 4, 3, 5, 6, 7),
    };
    const __m512i pair[4] = {
        _mm512_setr_epi64(0, 0, 1, 2, 3, 0, 0, 0),
        _mm512_setr_epi64(1, 4, 4, 5, 6, 0, 0, 0),
        _mm512_setr_epi64(2, 5, 7, 7, 8, 0, 0, 0),
        _mm512_setr_epi64(3, 6, 8, 9, 9, 0, 0, 0),
    };
    const __m512d m = _mm512_load_pd(s.mass);
    __m512d pm[4];
    for (int t = 0; t < 4; ++t) pm[t] = _mm512_permutexvar_pd(partner[t], m);
    const __m512d dt = _mm512_set1_pd(dt_scalar);

    __m512d x = _mm512_load_pd(s.x), y = _mm512_load_pd(s.y), z = _mm512_load_pd(s.z);
    __m512d vx = _mm512_load_pd(s.vx), vy = _mm512_load_pd(s.vy), vz = _mm512_load_pd(s.vz);

    for (int step = 0; step < steps; ++step) {
        const __m512d dxa = _mm512_sub_pd(_mm512_permutexvar_pd(pi_a, x), _mm512_permutexvar_pd(pj_a, x));
        const __m512d dya = _mm512_sub_pd(_mm512_permutexvar_pd(pi_a, y), _mm512_permutexvar_pd(pj_a, y));
        const __m512d dza = _mm512_sub_pd(_mm512_permutexvar_pd(pi_a, z), _mm512_permutexvar_pd(pj_a, z));
        const __m512d dxb = _mm512_sub_pd(_mm512_permutexvar_pd(pi_b, x), _mm512_permutexvar_pd(pj_b, x));
        const __m512d dyb = _mm512_sub_pd(_mm512_permutexvar_pd(pi_b, y), _mm512_permutexvar_pd(pj_b, y));
        const __m512d dzb = _mm512_sub_pd(_mm512_permutexvar_pd(pi_b, z), _mm512_permutexvar_pd(pj_b, z));
        const __m512d d2a = _mm512_add_pd(_mm512_add_pd(_mm512_mul_pd(dxa, dxa), _mm512_mul_pd(dya, dya)), _mm512_mul_pd(dza, dza));
        const __m512d d2b = _mm512_add_pd(_mm512_add_pd(_mm512_mul_pd(dxb, dxb), _mm512_mul_pd(dyb, dyb)), _mm512_mul_pd(dzb, dzb));
        const __m512d maga = _mm512_div_pd(dt, _mm512_mul_pd(d2a, _mm512_sqrt_pd(d2a)));
        const __m512d magb = _mm512_div_pd(dt, _mm512_mul_pd(d2b, _mm512_sqrt_pd(d2b)));
        for (int t = 0; t < 4; ++t) {
            const __m512d mag = _mm512_permutex2var_pd(maga, pair[t], magb);
            const __m512d px = _mm512_permutexvar_pd(partner[t], x);
            const __m512d py = _mm512_permutexvar_pd(partner[t], y);
            const __m512d pz = _mm512_permutexvar_pd(partner[t], z);
            vx = _mm512_add_pd(vx, _mm512_mul_pd(_mm512_mul_pd(_mm512_sub_pd(px, x), pm[t]), mag));
            vy = _mm512_add_pd(vy, _mm512_mul_pd(_mm512_mul_pd(_mm512_sub_pd(py, y), pm[t]), mag));
            vz = _mm512_add_pd(vz, _mm512_mul_pd(_mm512_mul_pd(_mm512_sub_pd(pz, z), pm[t]), mag));
        }
        x = _mm512_add_pd(x, _mm512_mul_pd(dt, vx));
        y = _mm512_add_pd(y, _mm512_mul_pd(dt, vy));
        z = _mm512_add_pd(z, _mm512_mul_pd(dt, vz));
    }
    _mm512_store_pd(s.x, x);
    _mm512_store_pd(s.y, y);
    _mm512_store_pd(s.z, z);
    _mm512_store_pd(s.vx, vx);
    _mm512_store_pd(s.vy, vy);
    _mm512_store_pd(s.vz, vz);
}

}  // namespace

int main() {
    System s = make_system();
    offset_momentum(s);
    std::printf("%.9f\n", energy(s));
    advance(s, 0.01, kSteps);
    std::printf("%.9f\n", energy(s));
}
