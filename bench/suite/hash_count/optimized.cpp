// Counts the k-mers of a random DNA string in a hash map and prints the most frequent ones, for several k: the same algorithm, tuned.
//  - the DNA is stored as 2-bit codes (A < C < G < T); a k-mer is a 2k-bit integer that moves with the window by a shift and an or;
//  - the hash map uses open addressing with linear probing over 8-byte slots (32-bit k-mer, 32-bit count), Fibonacci hashing and a
//    power-of-two size chosen from min(4^k, number of windows); the slot of the k-mer 16 windows ahead is prefetched;
//  - the top entries come from a full sort, as in the other versions, but of 64-bit keys (count inverted, then the k-mer code, whose
//    order is the alphabetical order of the k-mers) with a branchless introsort;
//  - the generator reduces modulo 2^31 - 1 with a shift and an add instead of a division.
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <vector>

namespace {

using u64 = uint64_t;

// The minimal standard generator of Park and Miller: every version of this program draws the same numbers.
class Random {
public:
    explicit Random(u64 seed) : state_(seed) {}
    u64 next() {
        const u64 x = state_ * 48271;
        u64 r = (x & 0x7fffffff) + (x >> 31);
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

class KmerCounts {
public:
    static constexpr uint32_t EMPTY = 0xffffffff;  // no k-mer of k <= 15 has this code
    struct Slot {
        uint32_t key, count;
    };

    explicit KmerCounts(size_t expected) {
        size_t capacity = 16;
        int bits = 4;
        while (capacity < expected + expected / 3 + 1) capacity <<= 1, ++bits;
        slots_.assign(capacity, Slot{EMPTY, 0});
        mask_ = uint32_t(capacity - 1);
        shift_ = 64 - bits;
    }
    uint32_t index(uint32_t key) const { return uint32_t((key * 0x9e3779b97f4a7c15ull) >> shift_); }
    void prefetch(uint32_t key) const { __builtin_prefetch(&slots_[index(key)], 1); }
    void add(uint32_t key) {
        uint32_t i = index(key);
        for (;;) {
            Slot& s = slots_[i];
            if (s.key == key) {
                ++s.count;
                return;
            }
            if (s.key == EMPTY) {
                s.key = key;
                s.count = 1;
                ++size_;
                return;
            }
            i = (i + 1) & mask_;
        }
    }
    size_t size() const { return size_; }
    const std::vector<Slot>& slots() const { return slots_; }

private:
    std::vector<Slot> slots_;
    uint32_t mask_ = 0;
    int shift_ = 0;
    size_t size_ = 0;
};

}  // namespace

int main() {
    const size_t length = 1'500'000;
    static const uint8_t base_codes[10] = {0, 0, 0, 1, 1, 2, 2, 3, 3, 3};  // "AAACCGGTTT": A and T are more frequent than C and G
    Random rng(7);
    std::vector<uint8_t> dna(length);
    for (uint8_t& b : dna) b = base_codes[rng.next() % 10];

    std::vector<uint32_t> codes;
    for (int k : {1, 2, 3, 4, 6, 8, 10}) {
        const size_t windows = length - k + 1;
        const uint32_t mask = uint32_t((u64(1) << (2 * k)) - 1);
        codes.resize(windows);
        uint32_t code = 0;
        for (int i = 0; i < k - 1; ++i) code = (code << 2) | dna[i];
        for (size_t i = 0; i < windows; ++i) {
            code = ((code << 2) | dna[i + k - 1]) & mask;
            codes[i] = code;
        }
        KmerCounts counts(std::min<u64>(u64(1) << (2 * k), windows));
        constexpr size_t AHEAD = 16;
        const size_t split = windows > AHEAD ? windows - AHEAD : 0;
        for (size_t i = 0; i < split; ++i) {
            counts.prefetch(codes[i + AHEAD]);
            counts.add(codes[i]);
        }
        for (size_t i = split; i < windows; ++i) counts.add(codes[i]);

        std::vector<u64> items;
        items.reserve(counts.size());
        for (const auto& s : counts.slots())
            if (s.key != KmerCounts::EMPTY) items.push_back((u64(0xffffffffu - s.count) << 32) | s.key);
        fast_sort(items);
        std::printf("k=%d: %zu distinct,", k, counts.size());
        for (size_t i = 0; i < items.size() && i < 5; ++i) {
            char kmer[17];
            const uint32_t key = uint32_t(items[i]);
            for (int j = 0; j < k; ++j) kmer[j] = "ACGT"[(key >> (2 * (k - 1 - j))) & 3];
            kmer[k] = 0;
            std::printf(" %s=%u", kmer, 0xffffffffu - uint32_t(items[i] >> 32));
        }
        std::printf("\n");
    }
}
