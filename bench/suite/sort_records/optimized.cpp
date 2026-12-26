// Sorts a million employee records by two keys (department, then salary from high to low; then name, then id),
// and three million floats by value: the same sorts as the other versions, tuned.
//  - the records are stored as columns; a sort does not move records but 16-byte keys that hold the whole sort key and the
//    record's index: (department, salary bits made unsigned and inverted, index) and (the name's bytes big-endian, id), which
//    compare as one 128-bit integer (names have at most 12 bytes; abbreviated keys as databases use them);
//  - the records are sorted by comparisons, as Cypra, C++ and Rust do for these keys: an introsort whose partition has no branches
//    (Lomuto, with the swap done unconditionally), median-of-3 or ninther pivots, insertion sort below 24 elements, heapsort if the
//    recursion gets too deep;
//  - the floats are sorted as 64-bit integers with the same order (sign handled by flipping bits) by an LSD radix sort with 11-bit
//    digits, the algorithm that Cypra's list.sort itself uses for a list of floats;
//  - the generator reduces modulo 2^31 - 1 with a shift and an add instead of a division.
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <format>
#include <string>
#include <vector>

namespace {

using u64 = uint64_t;
using u128 = unsigned __int128;

// The minimal standard generator of Park and Miller: every version of this program draws the same numbers.
class Random {
public:
    explicit Random(u64 seed) : state_(seed) {}
    u64 next() {
        const u64 x = state_ * 48271;
        u64 r = (x & 0x7fffffff) + (x >> 31);  // x mod (2^31 - 1), up to one subtraction away
        r = r >= 0x7fffffff ? r - 0x7fffffff : r;
        state_ = r;
        return r;
    }

private:
    u64 state_;
};

template <class T>
inline void sort2(T& a, T& b) {
    const T x = a, y = b;
    const bool swap = y < x;
    a = swap ? y : x;
    b = swap ? x : y;
}

template <class T>
inline void sort3(T& a, T& b, T& c) {
    sort2(a, b);
    sort2(b, c);
    sort2(a, b);
}

template <class T>
void insertion_sort(T* v, size_t n) {
    for (size_t i = 1; i < n; ++i) {
        const T x = v[i];
        size_t j = i;
        for (; j > 0 && x < v[j - 1]; --j) v[j] = v[j - 1];
        v[j] = x;
    }
}

// v[0] is the pivot; returns its final position. Afterwards v[0, p) < pivot <= v[p, n).
template <class T>
size_t partition(T* v, size_t n) {
    const T pivot = v[0];
    size_t lt = 1;
    for (size_t i = 1; i < n; ++i) {
        const T x = v[i];
        const bool smaller = x < pivot;
        v[i] = v[lt];
        v[lt] = x;
        lt += smaller;
    }
    std::swap(v[0], v[lt - 1]);
    return lt - 1;
}

template <class T>
void introsort(T* v, size_t n, int budget) {
    while (n > 24) {
        if (budget-- == 0) {
            std::make_heap(v, v + n);
            std::sort_heap(v, v + n);
            return;
        }
        const size_t mid = n / 2;
        if (n > 128) {
            sort3(v[0], v[mid], v[n - 1]);
            sort3(v[1], v[mid - 1], v[n - 2]);
            sort3(v[2], v[mid + 1], v[n - 3]);
            sort3(v[mid - 1], v[mid], v[mid + 1]);
        } else {
            sort3(v[0], v[mid], v[n - 1]);
        }
        std::swap(v[0], v[mid]);
        const size_t p = partition(v, n);
        if (p < n - p - 1) {
            introsort(v, p, budget);
            v += p + 1;
            n -= p + 1;
        } else {
            introsort(v + p + 1, n - p - 1, budget);
            n = p;
        }
    }
    insertion_sort(v, n);
}

template <class T>
void fast_sort(std::vector<T>& v) {
    int budget = 2;
    for (size_t n = v.size(); n > 1; n >>= 1) budget += 2;
    introsort(v.data(), v.size(), budget);
}

// LSD radix sort of 64-bit keys: 6 passes of 11 bits, all histograms in one read; a digit that is the same in every key is skipped.
void radix_sort(std::vector<uint64_t>& v) {
    constexpr int BITS = 11, PASSES = 6;
    constexpr size_t BUCKETS = size_t(1) << BITS;
    const size_t n = v.size();
    std::vector<uint64_t> buffer(n);
    std::vector<size_t> counts(PASSES * BUCKETS, 0);
    for (const uint64_t x : v)
        for (int p = 0; p < PASSES; ++p) ++counts[p * BUCKETS + ((x >> (p * BITS)) & (BUCKETS - 1))];
    uint64_t* src = v.data();
    uint64_t* dst = buffer.data();
    for (int p = 0; p < PASSES; ++p) {
        size_t* c = counts.data() + p * BUCKETS;
        if (c[(src[0] >> (p * BITS)) & (BUCKETS - 1)] == n) continue;
        size_t sum = 0;
        for (size_t b = 0; b < BUCKETS; ++b) {
            const size_t k = c[b];
            c[b] = sum;
            sum += k;
        }
        const int shift = p * BITS;
        for (size_t i = 0; i < n; ++i) {
            const uint64_t x = src[i];
            dst[c[(x >> shift) & (BUCKETS - 1)]++] = x;
        }
        std::swap(src, dst);
    }
    if (src != v.data()) std::memcpy(v.data(), src, n * sizeof(uint64_t));
}

// Bits of a double as an unsigned integer with the same order.
inline u64 order_bits(double d) {
    u64 b;
    std::memcpy(&b, &d, 8);
    return b ^ (u64(int64_t(b) >> 63) | 0x8000000000000000ull);
}
inline double from_order_bits(u64 b) {
    b ^= (b >> 63) ? 0x8000000000000000ull : ~0ull;
    double d;
    std::memcpy(&d, &b, 8);
    return d;
}

inline u64 load_be64(const char* p) {
    u64 x;
    std::memcpy(&x, p, 8);
    return __builtin_bswap64(x);
}
inline uint32_t load_be32(const char* p) {
    uint32_t x;
    std::memcpy(&x, p, 4);
    return __builtin_bswap32(x);
}

constexpr uint32_t N = 1'000'000;
constexpr uint32_t NAME = 16;  // bytes per name slot, zero padded

struct Staff {
    std::vector<char> names = std::vector<char>(size_t(N) * NAME, 0);
    std::vector<uint32_t> department = std::vector<uint32_t>(N);
    std::vector<double> salary = std::vector<double>(N);
    const char* name(uint32_t i) const { return names.data() + size_t(i) * NAME; }
};

u64 checksum(const std::vector<u128>& keys) {  // the record index is in the low 32 bits of every key
    u64 h = 0;
    for (const u128 k : keys) h = (h * 31 + uint32_t(k)) % 1'000'000'007;
    return h;
}

}  // namespace

int main() {
    Random rng(42);
    Staff staff;
    for (uint32_t i = 0; i < N; ++i) {
        uint32_t number = uint32_t(rng.next() % 1'000'000);
        char* name = staff.names.data() + size_t(i) * NAME;
        std::memcpy(name, "emp", 3);
        for (int d = 8; d >= 3; --d) {
            name[d] = char('0' + number % 10);
            number /= 10;
        }
        staff.department[i] = uint32_t(rng.next() % 100);
        staff.salary[i] = double(rng.next()) / 2147483647.0 * 100'000;
    }

    std::vector<u128> keys(N);
    for (uint32_t i = 0; i < N; ++i) {
        const u64 salary_desc = ~order_bits(staff.salary[i]);
        const u64 hi = (u64(staff.department[i]) << 32) | (salary_desc >> 32);
        const u64 lo = (salary_desc << 32) | i;
        keys[i] = (u128(hi) << 64) | lo;
    }
    fast_sort(keys);
    uint32_t first = uint32_t(keys.front()), last = uint32_t(keys.back());
    std::fputs(std::format("by department: checksum {}, first {} {} {:.4f}, last {} {} {:.4f}\n", checksum(keys), first, staff.department[first],
                           staff.salary[first], last, staff.department[last], staff.salary[last])
                   .c_str(),
               stdout);

    for (uint32_t i = 0; i < N; ++i) {
        const char* name = staff.name(i);
        if (name[12] != 0) {
            std::fputs("a name is longer than 12 bytes\n", stderr);
            return 1;
        }
        keys[i] = (u128(load_be64(name)) << 64) | (u64(load_be32(name + 8)) << 32) | i;  // the id of record i is i
    }
    fast_sort(keys);
    first = uint32_t(keys.front());
    last = uint32_t(keys.back());
    std::fputs(std::format("by name: checksum {}, first {} {}, last {} {}\n", checksum(keys), first, staff.name(first), last, staff.name(last)).c_str(),
               stdout);

    std::vector<u64> values(3'000'000);
    for (u64& v : values) v = order_bits(double(rng.next()) / 2147483647.0);
    radix_sort(values);
    const size_t n = values.size();
    std::fputs(std::format("floats: {:.9f} {:.9f} {:.9f} {:.9f} {:.9f}\n", from_order_bits(values[0]), from_order_bits(values[n / 4]),
                           from_order_bits(values[n / 2]), from_order_bits(values[3 * n / 4]), from_order_bits(values[n - 1]))
                   .c_str(),
               stdout);
}
