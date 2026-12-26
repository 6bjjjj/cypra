// string_builder, optimized C++: the same strings and lists as the program, with the same contents, and the same output; tuned
// without limits otherwise.
//  * Every row is formatted by hand (digits two at a time, no printf) into an arena that holds the rows one after the other, and
//    rows is the list of where each one lies; the tags of a row are a list of up to three names joined with spaces. The text is
//    then "\n".join(rows): one buffer of the right size and a copy of every row. A balance is printed from its integer cents:
//    the double cents / 100 printed with two decimals shows exactly these digits.
//  * text.split("\n"), line.split(";"), tags.split(" ") and text.split() give views into the text (pointer and length, or offset
//    and length for the 3 million words), found with AVX-512 masks of 64 bytes at a time; numbers are parsed by hand, and the
//    double of a balance is cents / 100.0, the correctly rounded value of the decimal, the same double that float() / strtod
//    give. The sum is taken in the same order, so it is the same.
//  * initials, text.replace(";", ",") and csv.upper() are built as new strings (64 bytes at a time) and counted afterwards.
//  * Counting by name uses a small open-addressing table of string views (no allocation, FNV-1a hash).
#include <immintrin.h>

#include <algorithm>
#include <bit>
#include <memory>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <string_view>
#include <vector>

static const char* const FIRST[16] = {"Ali",   "Sara",   "Omar",   "Noor",   "Zaid",  "Huda",   "Karim",   "Layla",
                                      "Yusuf", "Mariam", "Hassan", "Fatima", "Ahmed", "Zainab", "Mustafa", "Rana"};
static const char* const LAST[12] = {"Haddad", "Najjar", "Khalil", "Saleh", "Mansour", "Jaber", "Aziz", "Rahman", "Obeidi", "Jubouri", "Tamimi", "Dulaimi"};
static const char* const CITIES[16] = {"Baghdad",   "Basra",  "Mosul",  "Erbil",    "Najaf",  "Karbala", "Kirkuk", "Sulaymaniyah",
                                       "Nasiriyah", "Amarah", "Ramadi", "Fallujah", "Hillah", "Kut",     "Duhok",  "Samarra"};
static const char* const TAGS[8] = {"new", "vip", "late", "gift", "cash", "card", "online", "local"};

struct Random {
    std::uint64_t state;
    inline std::uint32_t below(std::uint32_t n) {
        const std::uint64_t x = state * 48271;
        std::uint64_t r = (x & 0x7fffffffULL) + (x >> 31);  // 2^31 = 1 (mod 2^31 - 1)
        r -= r >= 0x7fffffffULL ? 0x7fffffffULL : 0;
        state = r;
        return static_cast<std::uint32_t>(r % n);
    }
};

struct Name { const char* s; std::uint8_t n; };
static void names_of(const char* const* table, int count, Name* out) {
    for (int i = 0; i < count; ++i) out[i] = {table[i], static_cast<std::uint8_t>(std::strlen(table[i]))};
}

// "00" .. "99", for two digits at a time
static char pairs[200];

static inline char* put(char* p, const Name& name) {
    std::memcpy(p, name.s, name.n);
    return p + name.n;
}

// Counting table: keys are views into the text, at most 64 different ones.
struct Counter {
    struct Slot { const char* s = nullptr; std::uint32_t n = 0; std::uint32_t hash = 0; std::int64_t count = 0; };
    Slot slots[128];
    static inline std::uint32_t fnv(const char* s, std::uint32_t n) {
        std::uint32_t h = 2166136261u;
        for (std::uint32_t i = 0; i < n; ++i) h = (h ^ static_cast<unsigned char>(s[i])) * 16777619u;
        return h;
    }
    inline void add(const char* s, std::uint32_t n) {
        const std::uint32_t h = fnv(s, n);
        for (std::uint32_t i = h & 127;; i = (i + 1) & 127) {
            Slot& slot = slots[i];
            if (slot.s == nullptr) { slot = {s, n, h, 1}; return; }
            if (slot.hash == h && slot.n == n && std::memcmp(slot.s, s, n) == 0) { ++slot.count; return; }
        }
    }
    std::vector<std::pair<std::string_view, std::int64_t>> sorted() const {
        std::vector<std::pair<std::string_view, std::int64_t>> out;
        for (const Slot& slot : slots)
            if (slot.s) out.emplace_back(std::string_view(slot.s, slot.n), slot.count);
        std::sort(out.begin(), out.end());
        return out;
    }
};

int main() {
    constexpr int N = 800000;
    Name first[16], last[12], cities[16], tags[8];
    names_of(FIRST, 16, first);
    names_of(LAST, 12, last);
    names_of(CITIES, 16, cities);
    names_of(TAGS, 8, tags);
    for (int i = 0; i < 100; ++i) { pairs[2 * i] = static_cast<char>('0' + i / 10); pairs[2 * i + 1] = static_cast<char>('0' + i % 10); }

    // rows: a row is at most 7 + 1 + 7 + 1 + 7 + 1 + 12 + 1 + 2 + 1 + 8 + 1 + 3 * 7 bytes
    const std::size_t capacity = static_cast<std::size_t>(N) * 80;
    std::unique_ptr<char[]> arena(new char[capacity]);
    std::vector<std::uint32_t> row_start(N + 1);       // row i is arena[row_start[i] .. row_start[i + 1])
    char* p = arena.get();
    Random rng{11};
    for (int i = 0; i < N; ++i) {
        row_start[i] = static_cast<std::uint32_t>(p - arena.get());
        const Name& f = first[rng.below(16)];
        const Name& l = last[rng.below(12)];
        const Name& c = cities[rng.below(16)];
        const unsigned age = 18 + rng.below(60);
        const unsigned cents = rng.below(10000000);
        const unsigned count = 1 + rng.below(3);
        const Name* chosen[3];                         // [TAGS[rng.below(len(TAGS))] for _ in range(count)]
        for (unsigned k = 0; k < count; ++k) chosen[k] = &tags[rng.below(8)];
        unsigned v = static_cast<unsigned>(i);         // f"{i:07d}": i < 10^7
        std::memcpy(p + 5, pairs + 2 * (v % 100), 2); v /= 100;
        std::memcpy(p + 3, pairs + 2 * (v % 100), 2); v /= 100;
        std::memcpy(p + 1, pairs + 2 * (v % 100), 2); v /= 100;
        p[0] = static_cast<char>('0' + v);
        p += 7;
        *p++ = ';';
        p = put(p, f);
        *p++ = ' ';
        p = put(p, l);
        *p++ = ';';
        p = put(p, c);
        *p++ = ';';
        std::memcpy(p, pairs + 2 * age, 2);            // 18 <= age < 78
        p += 2;
        *p++ = ';';
        unsigned whole = cents / 100;
        char digits[8];
        int nd = 0;
        do { digits[nd++] = static_cast<char>('0' + whole % 10); whole /= 10; } while (whole);
        while (nd) *p++ = digits[--nd];
        *p++ = '.';
        std::memcpy(p, pairs + 2 * (cents % 100), 2);
        p += 2;
        *p++ = ';';
        for (unsigned k = 0; k < count; ++k) {         // " ".join(...)
            if (k) *p++ = ' ';
            p = put(p, *chosen[k]);
        }
    }
    row_start[N] = static_cast<std::uint32_t>(p - arena.get());
    // text = "\n".join(rows)
    const std::size_t size = row_start[N] + (N - 1);
    std::unique_ptr<char[]> text_buffer(new char[size + 128]);
    char* const text = text_buffer.get();
    {
        char* t = text;
        for (int i = 0; i < N; ++i) {
            const std::uint32_t n = row_start[i + 1] - row_start[i];
            std::memcpy(t, arena.get() + row_start[i], n);
            t += n;
            if (i + 1 < N) *t++ = '\n';
        }
    }
    std::memset(text + size, 0, 128);                  // zeros after the end: the 64-byte loads below may read past it
    arena.reset();
    std::vector<std::uint32_t>().swap(row_start);

    auto valid_bits = [&](std::size_t i) { return size - i >= 64 ? ~0ULL : (1ULL << (size - i)) - 1; };
    auto is = [](__m512i v, char c) { return _mm512_cmpeq_epi8_mask(v, _mm512_set1_epi8(c)); };

    // lines = text.split("\n")
    std::vector<std::string_view> lines;
    lines.reserve(N);
    {
        std::size_t from = 0;
        for (std::size_t i = 0; i < size; i += 64) {
            std::uint64_t nl = is(_mm512_loadu_si512(text + i), '\n') & valid_bits(i);
            while (nl) {
                const std::size_t at = i + std::countr_zero(nl);
                lines.emplace_back(text + from, at - from);
                from = at + 1;
                nl &= nl - 1;
            }
        }
        lines.emplace_back(text + from, size - from);
    }
    std::int64_t newlines = 0;                         // text.count("\n")
    for (std::size_t i = 0; i < size; i += 64) newlines += std::popcount(is(_mm512_loadu_si512(text + i), '\n') & valid_bits(i));
    std::printf("characters=%zu lines=%zu newlines=%lld\n", size, lines.size(), (long long)newlines);

    double total = 0.0;
    std::int64_t ages = 0, number_sum = 0;
    Counter per_city, per_tag;
    std::string_view longest;
    for (const std::string_view line : lines) {
        // number, name, city, age, balance, tags = line.split(";")
        std::string_view field[6];
        {
            const char* s = line.data();
            const char* const e = s + line.size();
            for (int k = 0; k < 5; ++k) {
                const char* semi = static_cast<const char*>(std::memchr(s, ';', static_cast<std::size_t>(e - s)));
                field[k] = std::string_view(s, static_cast<std::size_t>(semi - s));
                s = semi + 1;
            }
            field[5] = std::string_view(s, static_cast<std::size_t>(e - s));
        }
        std::int64_t cents = 0;                        // float(balance) = cents / 100.0
        for (const char ch : field[4]) if (ch != '.') cents = cents * 10 + (ch - '0');
        total += static_cast<double>(cents) / 100.0;
        std::int64_t age = 0;
        for (const char ch : field[3]) age = age * 10 + (ch - '0');
        ages += age;
        per_city.add(field[2].data(), static_cast<std::uint32_t>(field[2].size()));
        {                                              // for tag in tags.split(" ")
            const char* s = field[5].data();
            const char* const e = s + field[5].size();
            for (const char* q = s; q < e; ++q)
                if (*q == ' ') { per_tag.add(s, static_cast<std::uint32_t>(q - s)); s = q + 1; }
            per_tag.add(s, static_cast<std::uint32_t>(e - s));
        }
        if (field[1].size() > longest.size()) longest = field[1];
        std::int64_t number = 0;
        for (const char ch : field[0]) number = number * 10 + (ch - '0');
        number_sum += number;
    }
    std::printf("total=%.2f mean_age=%.4f longest=%.*s number_sum=%lld\n", total, static_cast<double>(ages) / lines.size(),
                (int)longest.size(), longest.data(), (long long)number_sum);

    // words = text.split(): the runs of characters that are not white space (' ' and '\t' .. '\r' in ASCII)
    struct Word { std::uint32_t at, n; };
    std::unique_ptr<Word[]> words(new Word[size / 2 + 1]);   // room for the most words there can be; only what is used is touched
    std::size_t n_words = 0;
    {
        const __m512i blank = _mm512_set1_epi8(' '), tab = _mm512_set1_epi8('\t'), four = _mm512_set1_epi8(4);
        std::uint64_t previous = 0;                    // was the last byte of the block before part of a word?
        std::size_t ended = 0;
        for (std::size_t i = 0; i < size; i += 64) {
            const std::uint64_t valid = valid_bits(i);
            const __m512i v = _mm512_loadu_si512(text + i);
            const std::uint64_t space = _mm512_cmpeq_epi8_mask(v, blank) | _mm512_cmple_epu8_mask(_mm512_sub_epi8(v, tab), four);
            const std::uint64_t word = ~space & valid;
            std::uint64_t starts = word & ~((word << 1) | previous);
            std::uint64_t ends = ~word & ((word << 1) | previous) & valid;   // first byte after a word
            previous = word >> 63;
            while (starts) { words[n_words++].at = static_cast<std::uint32_t>(i + std::countr_zero(starts)); starts &= starts - 1; }
            while (ends) {
                Word& w = words[ended++];
                w.n = static_cast<std::uint32_t>(i + std::countr_zero(ends) - w.at);
                ends &= ends - 1;
            }
        }
        if (ended < n_words) { words[ended].n = static_cast<std::uint32_t>(size - words[ended].at); ++ended; }
    }
    // initials = "".join(w[0] for w in words)
    std::string initials(n_words, '\0');
    for (std::size_t k = 0; k < n_words; ++k) initials[k] = text[words[k].at];
    std::int64_t initial_a = 0, initial_digit = 0;
    for (const char ch : initials) initial_a += ch == 'A';
    for (const char ch : initials) initial_digit += static_cast<unsigned char>(ch - '0') <= 9;
    std::printf("words=%zu initials=%zu A=%lld digits=%lld\n", n_words, initials.size(), (long long)initial_a, (long long)initial_digit);

    // csv = text.replace(";", ","); upper = csv.upper()
    std::unique_ptr<char[]> csv(new char[size + 128]), upper(new char[size + 128]);
    for (std::size_t i = 0; i < size; i += 64) {
        const __m512i v = _mm512_loadu_si512(text + i);
        _mm512_mask_storeu_epi8(csv.get() + i, valid_bits(i), _mm512_mask_blend_epi8(is(v, ';'), v, _mm512_set1_epi8(',')));
    }
    std::memset(csv.get() + size, 0, 128);
    for (std::size_t i = 0; i < size; i += 64) {
        const __m512i v = _mm512_loadu_si512(csv.get() + i);
        const __mmask64 lower = _mm512_cmple_epu8_mask(_mm512_sub_epi8(v, _mm512_set1_epi8('a')), _mm512_set1_epi8(25));
        _mm512_mask_storeu_epi8(upper.get() + i, valid_bits(i), _mm512_mask_sub_epi8(v, lower, v, _mm512_set1_epi8(0x20)));
    }
    std::memset(upper.get() + size, 0, 128);
    std::int64_t commas = 0, baghdad = 0, vip = 0;
    for (std::size_t i = 0; i < size; i += 64) commas += std::popcount(is(_mm512_loadu_si512(csv.get() + i), ',') & valid_bits(i));
    // upper.count("BAGHDAD"), upper.count("VIP"): neither word can overlap itself, so every place where it starts is counted
    {
        const char* u = upper.get();
        auto at = [&](std::size_t i) { return _mm512_loadu_si512(u + i); };
        for (std::size_t i = 0; i < size; i += 64) {
            const std::uint64_t valid = valid_bits(i);
            const __m512i u0 = at(i), u1 = at(i + 1), u2 = at(i + 2);
            vip += std::popcount(is(u0, 'V') & is(u1, 'I') & is(u2, 'P') & valid);
            const std::uint64_t b = is(u0, 'B') & is(u1, 'A') & is(u2, 'G') & valid;
            if (b) baghdad += std::popcount(b & is(at(i + 3), 'H') & is(at(i + 4), 'D') & is(at(i + 5), 'A') & is(at(i + 6), 'D'));
        }
    }
    std::printf("commas=%lld BAGHDAD=%lld VIP=%lld\n", (long long)commas, (long long)baghdad, (long long)vip);

    for (const auto& [city, n] : per_city.sorted()) std::printf("%-14.*s%8lld\n", (int)city.size(), city.data(), (long long)n);
    bool first_tag = true;
    for (const auto& [tag, n] : per_tag.sorted()) {
        std::printf("%s%.*s=%lld", first_tag ? "" : ", ", (int)tag.size(), tag.data(), (long long)n);
        first_tag = false;
    }
    std::printf("\n");
}
