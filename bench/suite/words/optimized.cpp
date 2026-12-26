// words, tuned C++: the same text (shakespeare.txt repeated REPEAT times, every copy processed), the same lower-casing,
// whitespace splitting, counting and output as ordinary.cpp.
// What the tuning changes:
//  - lower-casing in place with AVX2, 32 bytes per step (the text is ASCII; Python's whitespace set is used for splitting);
//  - word boundaries from the 64-bit whitespace mask of each block (AVX2 compares, shifts, tzcnt), not one test per character;
//  - an open-addressing hash table of 32-byte entries that holds the first 16 bytes of each word, so a lookup of a short
//    word is two 8-byte loads, a multiply hash and one compare; no allocation per word;
//  - every word is sorted by (count descending, word), as sorted() in the program and std::sort in ordinary.cpp, and the
//    first 20 are printed.
#include <immintrin.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

constexpr int REPEAT = 60;
constexpr size_t PAD = 128;  // spaces after the text: masks are read 64 bytes at a time, words 16 bytes at a time

struct Entry {
    uint64_t a, b;  // the first 16 bytes of the word, zero after its end
    const char* p;
    uint32_t len;
    uint32_t count;
};

static inline uint32_t ws32(__m256i v) {
    __m256i sp = _mm256_cmpeq_epi8(v, _mm256_set1_epi8(' '));
    __m256i t = _mm256_sub_epi8(v, _mm256_set1_epi8(9));  // \t \n \v \f \r
    __m256i ctl = _mm256_cmpeq_epi8(_mm256_min_epu8(t, _mm256_set1_epi8(4)), t);
    __m256i u = _mm256_sub_epi8(v, _mm256_set1_epi8(28));  // \x1c .. \x1f, which Python's str.split() also splits at
    __m256i fs = _mm256_cmpeq_epi8(_mm256_min_epu8(u, _mm256_set1_epi8(3)), u);
    return static_cast<uint32_t>(_mm256_movemask_epi8(_mm256_or_si256(sp, _mm256_or_si256(ctl, fs))));
}

static inline uint64_t ws_mask(const char* p) {
    return ws32(_mm256_loadu_si256(reinterpret_cast<const __m256i*>(p))) |
           static_cast<uint64_t>(ws32(_mm256_loadu_si256(reinterpret_cast<const __m256i*>(p + 32)))) << 32;
}

static inline uint64_t load8(const char* p) {
    uint64_t v;
    memcpy(&v, p, 8);
    return v;
}

static inline uint64_t low_bytes(uint64_t v, uint32_t n) { return n >= 8 ? v : v & ((1ull << (8 * n)) - 1); }

static inline uint64_t hash_word(uint64_t a, uint64_t b, const char* p, uint32_t len) {
    uint64_t h = (a ^ 0x9E3779B97F4A7C15ull) * 0xBF58476D1CE4E5B9ull;
    h ^= (b ^ len) * 0x94D049BB133111EBull;
    for (uint32_t i = 16; i < len; i += 8) h = (h ^ low_bytes(load8(p + i), len - i)) * 0xBF58476D1CE4E5B9ull;
    h ^= h >> 29;
    return h * 0xD6E8FEB86659FD93ull;
}

int main() {
    FILE* f = fopen("shakespeare.txt", "rb");
    if (!f) {
        fprintf(stderr, "cannot open shakespeare.txt\n");
        return 1;
    }
    fseek(f, 0, SEEK_END);
    size_t piece = static_cast<size_t>(ftell(f));
    fseek(f, 0, SEEK_SET);
    const size_t n = piece * REPEAT;
    std::vector<char> buf(n + PAD, ' ');
    char* text = buf.data();
    if (fread(text, 1, piece, f) != piece) {
        fprintf(stderr, "cannot read shakespeare.txt\n");
        return 1;
    }
    fclose(f);
    for (int k = 1; k < REPEAT; ++k) memcpy(text + k * piece, text, piece);

    // lower case, 32 bytes per step
    {
        const __m256i A = _mm256_set1_epi8('A'), span = _mm256_set1_epi8(25), bit = _mm256_set1_epi8(0x20);
        size_t i = 0;
        for (; i + 32 <= n; i += 32) {
            __m256i v = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(text + i));
            __m256i t = _mm256_sub_epi8(v, A);
            __m256i upper = _mm256_cmpeq_epi8(_mm256_min_epu8(t, span), t);
            _mm256_storeu_si256(reinterpret_cast<__m256i*>(text + i), _mm256_add_epi8(v, _mm256_and_si256(upper, bit)));
        }
        for (; i < n; ++i)
            if (text[i] >= 'A' && text[i] <= 'Z') text[i] += 0x20;
    }

    const size_t cap = 1 << 16;
    const size_t mask = cap - 1;
    std::vector<Entry> table(cap);
    size_t distinct = 0;
    uint64_t total = 0;
    static const uint64_t keep[17][2] = {
        {0, 0}, {0xFFull, 0}, {0xFFFFull, 0}, {0xFFFFFFull, 0}, {0xFFFFFFFFull, 0}, {0xFFFFFFFFFFull, 0},
        {0xFFFFFFFFFFFFull, 0}, {0xFFFFFFFFFFFFFFull, 0}, {~0ull, 0}, {~0ull, 0xFFull}, {~0ull, 0xFFFFull},
        {~0ull, 0xFFFFFFull}, {~0ull, 0xFFFFFFFFull}, {~0ull, 0xFFFFFFFFFFull}, {~0ull, 0xFFFFFFFFFFFFull},
        {~0ull, 0xFFFFFFFFFFFFFFull}, {~0ull, ~0ull}};

    // Word boundaries come from the whitespace mask of each 64-byte block: a word starts at a non-space after a space and
    // ends at a space after a non-space. Both kinds of boundary alternate, so they are taken from the masks in order.
    auto count_word = [&](const char* p, uint32_t len) {
        const uint32_t k = len < 16 ? len : 16;
        const uint64_t a = load8(p) & keep[k][0], b = load8(p + 8) & keep[k][1];
        size_t i = hash_word(a, b, p, len) & mask;
        for (;;) {
            Entry& e = table[i];
            if (e.count == 0) {
                e = Entry{a, b, p, len, 1};
                ++distinct;
                return;
            }
            if (e.a == a && e.b == b && e.len == len && (len <= 16 || memcmp(e.p + 16, p + 16, len - 16) == 0)) {
                ++e.count;
                return;
            }
            i = (i + 1) & mask;
        }
    };
    uint64_t carry = 0;  // 1 when the last byte of the previous block is not whitespace
    size_t word_start = 0;
    bool in_word = false;
    for (size_t base = 0; base <= n; base += 64) {  // the padding after the text is whitespace, so the last word ends
        const uint64_t ws = ws_mask(text + base), word = ~ws;
        const uint64_t before = word << 1 | carry;
        uint64_t starts = word & ~before, ends = ws & before;
        carry = word >> 63;
        while (starts | ends) {
            if (in_word) {
                const size_t end = base + __builtin_ctzll(ends);
                ends &= ends - 1;
                count_word(text + word_start, static_cast<uint32_t>(end - word_start));
                ++total;
                in_word = false;
            } else {
                word_start = base + __builtin_ctzll(starts);
                starts &= starts - 1;
                in_word = true;
            }
        }
    }

    std::vector<const Entry*> items;
    items.reserve(distinct);
    for (const Entry& e : table)
        if (e.count) items.push_back(&e);
    auto before = [](const Entry* x, const Entry* y) {
        if (x->count != y->count) return x->count > y->count;
        int c = memcmp(x->p, y->p, std::min(x->len, y->len));
        return c != 0 ? c < 0 : x->len < y->len;
    };
    const size_t top = std::min<size_t>(20, items.size());
    std::sort(items.begin(), items.end(), before);
    printf("%zu distinct words, %llu words\n", distinct, static_cast<unsigned long long>(total));
    for (size_t k = 0; k < top; ++k) printf("%8u %.*s\n", items[k]->count, static_cast<int>(items[k]->len), items[k]->p);
    return 0;
}
