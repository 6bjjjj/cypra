// A small ray tracer: spheres, a checkered floor, shadows, mirrors, glass and anti-aliasing. The program of main.cyp tuned by an
// expert, single-threaded, with the same arithmetic: every number is computed by the same operations in the same order (no fused
// multiply-adds: -ffp-contract=off), so the picture has the same bytes. What differs is how the work is laid out:
//   * the spheres are a structure of arrays, and one ray meets 8 of them at once in the vector registers (AVX-512); the square
//     root is taken only when one of them is met, and the nearest one is the first of the smallest distance, as in the loop
//     of the original;
//   * no virtual calls and no optional results: the search returns which shape and the distance, and only the nearest hit
//     gets its point, normal and material;
//   * pow(0, shine) is not computed (it is 0, and adding 0 changes nothing), and the bytes are summed as the pixels are made,
//     without a picture in memory.
// One core, 1280 x 720 pixels with 4 rays each, and a checksum of the bytes.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <limits>
#include <numbers>
#if defined(__AVX512F__)
#include <immintrin.h>
#endif

struct Vec {
    double x, y, z;
};
static inline Vec operator+(Vec a, Vec b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
static inline Vec operator-(Vec a, Vec b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
static inline Vec operator*(Vec a, double k) { return {a.x * k, a.y * k, a.z * k}; }
static inline Vec operator-(Vec a) { return {-a.x, -a.y, -a.z}; }
static inline double dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static inline Vec tint(Vec a, Vec b) { return {a.x * b.x, a.y * b.y, a.z * b.z}; }
static inline double length(Vec a) { return std::sqrt(dot(a, a)); }
static inline Vec unit(Vec a) { return a * (1 / length(a)); }
static inline Vec reflect(Vec a, Vec n) { return a - n * (2 * dot(a, n)); }

struct Material {
    Vec color;
    double shine = 0.0, mirror = 0.0, glass = 0.0;     // glass: refraction index, 0 for opaque
};

constexpr double INF = std::numeric_limits<double>::infinity();
constexpr int MOST = 16;                               // spheres, a multiple of 8

struct Scene {
    double floor_height;
    Material light, dark;
    int count = 0;
    alignas(64) double cx[MOST], cy[MOST], cz[MOST], rr[MOST], inv_r[MOST];       // centre, radius squared, 1 / radius
    Material materials[MOST];

    void add(Vec centre, double radius, Material m) {
        cx[count] = centre.x; cy[count] = centre.y; cz[count] = centre.z;
        rr[count] = radius * radius; inv_r[count] = 1 / radius; materials[count] = m;
        count++;
    }
    void pad() {                                       // spheres that no ray meets: c = |oc|^2 + 1 > b^2
        for (int i = count; i < MOST; i++) { cx[i] = cy[i] = cz[i] = 0; rr[i] = -1; inv_r[i] = 0; }
    }
};

// The nearest shape in front of the origin: -1 nothing, 0 the floor, 1 + i sphere i
struct Near {
    int what;
    double t;
};

static inline Near nearest(const Scene& s, Vec o, Vec d) {
    Near best{-1, INF};
    if (!(std::abs(d.y) < 1e-9)) {                     // the floor comes first, as in the list of shapes
        double t = (s.floor_height - o.y) / d.y;
        if (!(t < 1e-6)) {
            Vec p = o + d * t;
            if (!(std::abs(p.x) > 20 || std::abs(p.z) > 40)) best = {0, t};
        }
    }
#if defined(__AVX512F__)
    const __m512d ox = _mm512_set1_pd(o.x), oy = _mm512_set1_pd(o.y), oz = _mm512_set1_pd(o.z);
    const __m512d dx = _mm512_set1_pd(d.x), dy = _mm512_set1_pd(d.y), dz = _mm512_set1_pd(d.z);
    const __m512d eps = _mm512_set1_pd(1e-6), zero = _mm512_setzero_pd();
    for (int g = 0; g < MOST / 8; g++) {
        const int i = 8 * g;
        __m512d ocx = _mm512_sub_pd(ox, _mm512_load_pd(s.cx + i));
        __m512d ocy = _mm512_sub_pd(oy, _mm512_load_pd(s.cy + i));
        __m512d ocz = _mm512_sub_pd(oz, _mm512_load_pd(s.cz + i));
        __m512d b = _mm512_add_pd(_mm512_add_pd(_mm512_mul_pd(ocx, dx), _mm512_mul_pd(ocy, dy)), _mm512_mul_pd(ocz, dz));
        __m512d oo = _mm512_add_pd(_mm512_add_pd(_mm512_mul_pd(ocx, ocx), _mm512_mul_pd(ocy, ocy)), _mm512_mul_pd(ocz, ocz));
        __m512d c = _mm512_sub_pd(oo, _mm512_load_pd(s.rr + i));
        __m512d disc = _mm512_sub_pd(_mm512_mul_pd(b, b), c);
        const __mmask8 met = _mm512_cmp_pd_mask(disc, zero, _CMP_GE_OQ);        // not disc < 0
        if (!met) continue;                            // most rays miss most spheres: no square root then
        __m512d root = _mm512_maskz_sqrt_pd(met, disc);
        __m512d nb = _mm512_sub_pd(zero, b);
        __m512d t0 = _mm512_sub_pd(nb, root), t1 = _mm512_add_pd(nb, root);
        const __mmask8 near0 = _mm512_cmp_pd_mask(t0, eps, _CMP_GT_OQ), near1 = _mm512_cmp_pd_mask(t1, eps, _CMP_GT_OQ);
        const __mmask8 hits = met & (near0 | near1);
        if (!hits) continue;
        alignas(64) double t[8];
        _mm512_store_pd(t, _mm512_mask_blend_pd(near0, t1, t0));
        for (unsigned m = hits; m; m &= m - 1) {      // in the order of the spheres: the first of the smallest distance stays
            const int lane = __builtin_ctz(m);
            if (t[lane] < best.t) best = {1 + i + lane, t[lane]};
        }
    }
#else
    for (int i = 0; i < s.count; i++) {
        double ocx = o.x - s.cx[i], ocy = o.y - s.cy[i], ocz = o.z - s.cz[i];
        double b = ocx * d.x + ocy * d.y + ocz * d.z;
        double c = (ocx * ocx + ocy * ocy + ocz * ocz) - s.rr[i];
        double disc = b * b - c;
        if (disc < 0) continue;
        double root = std::sqrt(disc);
        double t = -b - root;
        if (!(t > 1e-6)) t = -b + root;
        if (t > 1e-6 && t < best.t) best = {1 + i, t};
    }
#endif
    return best;
}

const Vec WHITE{1, 1, 1};
struct Light { Vec pos; double power; };
constexpr Light LIGHTS[] = {{{-6, 9, -4}, 0.8}, {{7, 5, -6}, 0.35}};

static inline const Material& material_of(const Scene& s, Near h, Vec p) {
    if (h.what > 0) return s.materials[h.what - 1];
    long long squares = static_cast<long long>(std::floor(p.x)) + static_cast<long long>(std::floor(p.z));
    return (squares & 1) ? s.dark : s.light;
}

static Vec trace(const Scene& s, Vec origin, Vec d, int depth);

// Snell's law, or a reflection where the light cannot leave the glass
static Vec refract(const Scene& s, Vec point, Vec normal, double glass, Vec d, int depth) {
    const bool entering = dot(d, normal) < 0;
    const Vec n = entering ? normal : -normal;
    const double eta = entering ? 1 / glass : glass;
    const double cos = -dot(d, n);
    const double k = 1 - eta * eta * (1 - cos * cos);
    if (k < 0) return trace(s, point + n * 1e-4, reflect(d, n), depth + 1);
    const Vec t = d * eta + n * (eta * cos - std::sqrt(k));
    return trace(s, point - n * 1e-4, unit(t), depth + 1);
}

// The colour seen from origin in direction d. Mirrors and glass follow the ray up to 5 times.
static Vec trace(const Scene& s, Vec origin, Vec d, int depth) {
    const Near h = nearest(s, origin, d);
    if (h.what < 0) {
        const double k = 0.5 * (d.y + 1);
        return WHITE * (1 - k) + Vec{0.4, 0.6, 1.0} * k;
    }
    const Vec p = origin + d * h.t;
    Vec n;
    if (h.what > 0) {
        const int i = h.what - 1;
        n = (p - Vec{s.cx[i], s.cy[i], s.cz[i]}) * s.inv_r[i];
    } else n = {0, 1, 0};
    const Material& m = material_of(s, h, p);
    Vec color = m.color * 0.12;
    const Vec start = p + n * 1e-4;
    for (const Light& light : LIGHTS) {
        const Vec to_light = light.pos - p;
        const double dist = length(to_light);
        const Vec l = to_light * (1 / dist);
        const double facing = dot(n, l);
        if (facing <= 0) continue;
        const Near block = nearest(s, start, l);
        if (block.what >= 0 && block.t < dist) {
            const double glass = block.what > 0 ? s.materials[block.what - 1].glass : 0.0;
            if (glass == 0) continue;
        }
        color = color + m.color * (facing * light.power);
        if (m.shine > 0) {
            const double spec = std::max(0.0, dot(reflect(-l, n), -d));
            if (spec > 0) color = color + WHITE * (std::pow(spec, m.shine) * light.power);
        }
    }
    if (depth < 5) {
        if (m.mirror > 0) {
            const Vec r = trace(s, start, reflect(d, n), depth + 1);
            color = color * (1 - m.mirror) + r * m.mirror;
        }
        if (m.glass > 0) color = color * 0.1 + tint(refract(s, p, n, m.glass, d, depth), m.color) * 0.9;
    }
    return color;
}

static Scene build_scene() {
    Scene s;
    s.floor_height = -1;
    s.light = Material{{0.9, 0.9, 0.85}};
    s.dark = Material{{0.25, 0.3, 0.35}, 0.0, 0.15};
    s.add({0, 0, 6}, 1, Material{{0.9, 0.2, 0.2}, 50.0, 0.2});
    s.add({-2.2, 0.2, 7}, 1.2, Material{{0.9, 0.9, 0.9}, 200.0, 0.8});
    s.add({1.6, -0.3, 4.2}, 0.7, Material{{0.95, 1, 0.95}, 100.0, 0.0, 1.5});
    for (int i = 0; i < 8; i++) {
        double a = i * std::numbers::pi / 4;
        Vec hue{0.5 + 0.5 * std::cos(a), 0.5 + 0.5 * std::cos(a + 2.1), 0.5 + 0.5 * std::cos(a + 4.2)};
        s.add({3.2 * std::cos(a), -0.75, 6 + 3.2 * std::sin(a)}, 0.25, Material{hue, 20.0});
    }
    s.pad();
    return s;
}

static inline int to_byte(double x) { return static_cast<uint8_t>(255 * std::pow(std::min(1.0, std::max(0.0, x)), 1 / 2.2) + 0.5); }

int main() {
    const int width = 1280, height = width * 9 / 16, samples = 4;
    const Scene scene = build_scene();
    const Vec eye{0, 0.8, -1};
    long long total = 0, digest = 0;
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
            Vec c{0, 0, 0};
            for (int i = 0; i < samples; i++) {
                double u = (x + (i % 2) * 0.5 + 0.25 - width / 2.0) / width * 1.6;
                double v = (height / 2.0 - y - (i / 2) * 0.5 - 0.25) / width * 1.6;
                c = c + trace(scene, eye, unit(Vec{u, v - 0.05, 1}), 0);
            }
            c = c * (1.0 / samples);
            for (double channel : {c.x, c.y, c.z}) {
                int b = to_byte(channel);
                total += b;
                digest = (digest * 31 + b) % 1000000007;
            }
        }
    }
    std::printf("%d x %d pixels, 4 rays each\n", width, height);
    std::printf("sum of the bytes %lld, digest %lld\n", total, digest);
}
