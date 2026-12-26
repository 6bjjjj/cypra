// csv_stats, tuned C++: the same parser rules (quoted fields, doubled quotes, line breaks inside quotes), the same
// column statistics and the same output as ordinary.cpp.
// What the tuning changes:
//  - fields are (pointer, length) records stored column by column (one vector per column, filled while parsing), so the
//    statistics read each column sequentially; unquoted fields and quoted fields without doubled quotes point into the
//    text, only fields with doubled quotes are copied (into one arena that is never initialised);
//  - AVX2 finds the end of unquoted fields (',' or '\n') and the next quote, 32 bytes at a time;
//  - numbers: [-]digits[.digits] with at most 19 digits by the exact fast path (Clinger), anything else by std::from_chars
//    (as in ordinary.cpp); describe() builds the lists of the program and of ordinary.cpp (present values, numbers or, for a
//    text column, lengths) in vectors that are allocated once, then takes count, sum, sum of squares, min and max from them;
//  - text columns: an open-addressing hash table that keeps the first 16 bytes of each value next to its hash and count,
//    so short values are compared without reading the text; it starts small and doubles; no allocation per value.
#include <immintrin.h>

#include <algorithm>
#include <charconv>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

constexpr size_t PAD = 64;  // zero bytes after the text and after the arena

struct Field {
    const char* p;
    uint64_t len;
};

[[noreturn]] static void fail(const std::string& what) { throw std::runtime_error(what); }

static inline uint32_t mask_eq(__m256i v, char c) {
    return static_cast<uint32_t>(_mm256_movemask_epi8(_mm256_cmpeq_epi8(v, _mm256_set1_epi8(c))));
}

static inline const char* find_quote(const char* p, const char* end) {  // end[0 .. 32) is readable
    for (; p < end; p += 32) {
        uint32_t m = mask_eq(_mm256_loadu_si256(reinterpret_cast<const __m256i*>(p)), '"');
        if (m) {
            p += __builtin_ctz(m);
            return p < end ? p : end;
        }
    }
    return end;
}

struct Table {
    std::vector<Field> header;
    std::vector<std::vector<Field>> columns;
    std::unique_ptr<char[]> arena;
};

static void parse_csv(const char* text, size_t n, Table& t) {
    t.arena.reset(new char[n + PAD]);
    char* arena = t.arena.get();
    size_t arena_len = 0, in_row = 0, row = 0;
    const char* p = text;
    const char* end = text + n;
    while (p < end) {
        Field f;
        if (*p == '"') {
            const char* start = ++p;
            const char* q = find_quote(p, end);
            if (q >= end) fail("unterminated quoted field");
            if (q[1] != '"') {  // no doubled quotes: the field is the text between the quotes
                f = {start, static_cast<uint64_t>(q - start)};
                p = q + 1;
            } else {
                char* out = arena + arena_len;
                char* o = out;
                for (;;) {
                    memcpy(o, p, q - p);
                    o += q - p;
                    if (q + 1 < end && q[1] == '"') {
                        *o++ = '"';
                        p = q + 2;
                        q = find_quote(p, end);
                        if (q >= end) fail("unterminated quoted field");
                    } else {
                        p = q + 1;
                        break;
                    }
                }
                f = {out, static_cast<uint64_t>(o - out)};
                arena_len += o - out;
            }
        } else {
            const char* start = p;
            for (;;) {
                __m256i v = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(p));
                uint32_t m = mask_eq(v, ',') | mask_eq(v, '\n') | mask_eq(v, '\0');  // the zero padding stops the last field
                if (m) {
                    p += __builtin_ctz(m);
                    break;
                }
                p += 32;
            }
            if (p > end) p = end;
            f = {start, static_cast<uint64_t>(p - start)};
        }
        if (row == 0) {
            t.header.push_back(f);
        } else {
            if (in_row >= t.header.size()) fail("row " + std::to_string(row) + " has more fields than the header");
            t.columns[in_row].push_back(f);
        }
        ++in_row;
        if (p >= end || *p == '\n') {
            if (row == 0) {
                t.columns.resize(t.header.size());
                for (auto& c : t.columns) c.reserve(n / 64);
            } else if (in_row != t.header.size()) {
                fail("row " + std::to_string(row) + " has " + std::to_string(in_row) + " fields, the header " + std::to_string(t.header.size()));
            }
            in_row = 0;
            ++row;
            ++p;
        } else if (*p == ',') {
            ++p;
        } else {
            fail("unexpected character after a quoted field at " + std::to_string(p - text));
        }
    }
    memset(arena + arena_len, 0, PAD);
}

static const double kPow10[23] = {1e0,  1e1,  1e2,  1e3,  1e4,  1e5,  1e6,  1e7,  1e8,  1e9,  1e10, 1e11,
                                  1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22};

// The value of a field as std::from_chars reads it (the whole field), or false.
static inline bool to_number(const char* p, size_t len, double& out) {
    const char* e = p + len;
    const char* s = p;
    bool neg = s < e && *s == '-';
    s += neg;
    uint64_t m = 0;
    const char* d0 = s;
    while (s < e && static_cast<unsigned char>(*s - '0') < 10) m = m * 10 + (*s++ - '0');
    size_t nint = s - d0, nfrac = 0;
    bool dot = s < e && *s == '.';
    if (dot) {
        const char* f0 = ++s;
        while (s < e && static_cast<unsigned char>(*s - '0') < 10) m = m * 10 + (*s++ - '0');
        nfrac = s - f0;
    }
    if (s == e && nint > 0 && (nfrac > 0 || !dot) && nint + nfrac <= 19 && m <= (1ull << 53)) {
        double d = nfrac ? static_cast<double>(m) / kPow10[nfrac] : static_cast<double>(m);
        out = neg ? -d : d;
        return true;
    }
    auto [end, ec] = std::from_chars(p, e, out);
    return ec == std::errc() && end == e;
}

struct Slot {
    uint64_t hash;
    uint64_t a, b;  // the first 16 bytes of the value, zero after its end
    const char* p;
    uint32_t len;
    uint32_t count;
};

static inline uint64_t load8(const char* p) {
    uint64_t w;
    memcpy(&w, p, 8);
    return w;
}

// Every field is followed by at least 16 readable bytes (the text or the arena and their zero pads).
static inline void prefix(const char* p, size_t n, uint64_t& a, uint64_t& b) {
    a = load8(p);
    b = load8(p + 8);
    if (n < 8) {
        a &= (1ull << (8 * n)) - 1;
        b = 0;
    } else if (n < 16) {
        b &= (1ull << (8 * (n - 8))) - 1;
    }
}

static inline uint64_t hash_value(uint64_t a, uint64_t b, const char* p, size_t n) {
    uint64_t h = (a ^ 0x9E3779B97F4A7C15ull) * 0xBF58476D1CE4E5B9ull;
    h ^= (b ^ n) * 0x94D049BB133111EBull;
    for (size_t i = 16; i < n; i += 8) {
        uint64_t w = load8(p + i);
        if (n - i < 8) w &= (1ull << (8 * (n - i))) - 1;
        h = (h ^ w) * 0xFF51AFD7ED558CCDull;
        h ^= h >> 32;
    }
    h ^= h >> 29;
    h *= 0xBF58476D1CE4E5B9ull;
    return h ^ (h >> 32);
}

// The lists of describe() in the program, kept between the columns so that they are allocated once.
struct Lists {
    std::vector<Field> present;
    std::vector<double> numbers;
    std::vector<uint32_t> lengths;
};

static void describe(const Field& name, const std::vector<Field>& column, std::vector<Slot>& slots, Lists& lists) {
    // present = [v for v in column if v != ""]
    std::vector<Field>& present_list = lists.present;
    present_list.clear();
    for (const Field& f : column)
        if (f.len != 0) present_list.push_back(f);
    size_t missing = column.size() - present_list.size();
    // numbers = [float(v) for v in present], or None at the first value that is not a number
    std::vector<double>& numbers = lists.numbers;
    numbers.clear();
    bool numeric = true;
    for (const Field& f : present_list) {
        double x;
        if (!to_number(f.p, f.len, x)) {
            numeric = false;
            break;
        }
        numbers.push_back(x);
    }
    if (numeric && !numbers.empty()) {
        const size_t count = numbers.size();
        double sum = 0, squares = 0, lo = numbers[0], hi = numbers[0];
        for (const double x : numbers) {
            sum += x;
            squares += x * x;
            if (x < lo) lo = x;
            if (x > hi) hi = x;
        }
        const double mean = sum / count;
        const double variance = squares / count - mean * mean;
        printf("%.*s: numeric, count %zu, missing %zu, min %.4f, max %.4f, mean %.4f, std %.4f\n", static_cast<int>(name.len), name.p,
               count, missing, lo, hi, mean, std::sqrt(std::max(variance, 0.0)));
        return;
    }
    // distinct values: open addressing, at most half full; it starts small and doubles (rehashing by the stored hash)
    size_t cap = 1024, mask = cap - 1;
    slots.assign(cap, Slot{});
    size_t distinct = 0;
    const size_t present = present_list.size();
    for (const Field& f : present_list) {
        uint64_t a, b;
        prefix(f.p, f.len, a, b);
        const uint64_t h = hash_value(a, b, f.p, f.len);
        for (size_t i = h & mask;; i = (i + 1) & mask) {
            Slot& s = slots[i];
            if (s.count == 0) {
                s = Slot{h, a, b, f.p, static_cast<uint32_t>(f.len), 1};
                ++distinct;
                break;
            }
            if (s.hash == h && s.a == a && s.b == b && s.len == f.len && (f.len <= 16 || memcmp(s.p + 16, f.p + 16, f.len - 16) == 0)) {
                ++s.count;
                break;
            }
        }
        if (2 * distinct > cap) {
            std::vector<Slot> old(2 * cap, Slot{});
            old.swap(slots);
            cap *= 2;
            mask = cap - 1;
            for (const Slot& s : old)
                if (s.count) {
                    size_t i = s.hash & mask;
                    while (slots[i].count) i = (i + 1) & mask;
                    slots[i] = s;
                }
        }
    }
    // lengths = [len(v) for v in present]
    std::vector<uint32_t>& lengths = lists.lengths;
    lengths.clear();
    for (const Field& f : present_list) lengths.push_back(static_cast<uint32_t>(f.len));
    size_t shortest = SIZE_MAX, longest = 0, total = 0;
    for (const uint32_t len : lengths) shortest = std::min<size_t>(shortest, len);
    for (const uint32_t len : lengths) longest = std::max<size_t>(longest, len);
    for (const uint32_t len : lengths) total += len;
    const Slot* top = nullptr;
    for (const Slot& s : slots) {
        if (!s.count) continue;
        if (!top || s.count > top->count) {
            top = &s;
        } else if (s.count == top->count) {
            int c = memcmp(s.p, top->p, std::min(s.len, top->len));
            if (c < 0 || (c == 0 && s.len < top->len)) top = &s;
        }
    }
    printf("%.*s: text, count %zu, missing %zu, distinct %zu, top [%.*s] x %u, length %zu..%zu, mean length %.3f\n",
           static_cast<int>(name.len), name.p, present, missing, distinct, top ? static_cast<int>(top->len) : 0, top ? top->p : "",
           top ? top->count : 0u, present ? shortest : 0, longest, static_cast<double>(total) / present);
}

int main() {
    FILE* file = fopen("input.csv", "rb");
    if (!file) {
        fprintf(stderr, "cannot open input.csv\n");
        return 1;
    }
    fseek(file, 0, SEEK_END);
    size_t n = static_cast<size_t>(ftell(file));
    fseek(file, 0, SEEK_SET);
    std::unique_ptr<char[]> text(new char[n + PAD]);
    if (fread(text.get(), 1, n, file) != n) {
        fprintf(stderr, "cannot read input.csv\n");
        return 1;
    }
    fclose(file);
    memset(text.get() + n, 0, PAD);

    Table t;
    parse_csv(text.get(), n, t);
    printf("%zu rows, %zu columns\n", t.columns.empty() ? 0 : t.columns[0].size(), t.header.size());
    std::vector<Slot> slots;
    Lists lists;
    for (size_t j = 0; j < t.header.size(); ++j) describe(t.header[j], t.columns[j], slots, lists);
    return 0;
}
