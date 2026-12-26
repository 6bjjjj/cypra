// lexer, tuned C++: the same tokens (kind, text or value, line) in a token list, then the same counting and output as
// ordinary.cpp.
// What the tuning changes:
//  - one 256-entry class table decides what a character starts; identifier characters, digits and hex digits come from
//    bit tables, not from <cctype> calls;
//  - tokens are 16-byte records in one vector: no string per token. Identifiers and operators keep offset and length in
//    the source; strings are decoded into one reused arena; integer and float literals are converted while lexing (floats
//    with the exact fast path, std::from_chars otherwise), so the counting pass only adds;
//  - keywords: a 64-entry table indexed by a hash of (length, first, last character), then one memcmp;
//  - operators: a 65536-entry table for two-character operators and a 256-entry table for one-character ones;
//  - AVX2 skips indentation, finds the end of comments and the end of strings.
#include <immintrin.h>

#include <algorithm>
#include <charconv>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

constexpr size_t PAD = 64;  // zero bytes after the text

enum : uint8_t { K_IDENT, K_KEYWORD, K_INT, K_FLOAT, K_STRING, K_OP, K_COUNT };
static const char* const kKindNames[K_COUNT] = {"ident", "keyword", "int", "float", "string", "op"};

enum : uint8_t { C_OTHER, C_SPACE, C_NEWLINE, C_HASH, C_ALPHA, C_DIGIT, C_QUOTE, C_OP, C_END };

struct Tok {
    uint8_t kind;
    uint8_t op;
    uint16_t unused;
    uint32_t line;
    union {
        struct {
            uint32_t off, len;
        } text;  // identifiers and keywords: in the source; strings: in the arena
        int64_t ival;
        double fval;
    };
};
static_assert(sizeof(Tok) == 16);

static const char* const kKeywords[] = {"fn",  "let", "if",  "else",  "while", "for",      "in",    "return", "true",
                                        "false", "null", "and", "or", "not", "break", "continue", "struct"};
static const char* const kOps[] = {"==", "!=", "<=", ">=", "&&", "||", "->", "+=", "-=", "*=", "/=", "::",
                                   "+",  "-",  "*",  "/",  "%",  "<",  ">",  "=",  "!",  "&",  "|",  "^",
                                   "~",  "(",  ")",  "{",  "}",  "[",  "]",  ",",  ";",  ".",  ":"};
constexpr int kOpCount = sizeof kOps / sizeof kOps[0];

struct Tables {
    uint8_t cls[256] = {};
    bool ident[256] = {};
    bool digit[256] = {};
    bool hex[256] = {};
    uint8_t op1[256] = {};       // operator number + 1
    uint8_t op2[65536] = {};     // indexed by the two bytes, little-endian
    int8_t keyword[64];          // keyword number, or -1
    uint8_t keyword_len[64] = {};
    Tables() {
        for (int c = 0; c < 256; ++c) {
            bool alpha = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
            digit[c] = c >= '0' && c <= '9';
            ident[c] = alpha || digit[c];
            hex[c] = digit[c] || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
            cls[c] = alpha ? C_ALPHA : digit[c] ? C_DIGIT : C_OTHER;
        }
        cls[' '] = cls['\t'] = cls['\r'] = C_SPACE;
        cls['\n'] = C_NEWLINE;
        cls['#'] = C_HASH;
        cls['"'] = C_QUOTE;
        cls[0] = C_END;
        for (int k = 0; k < kOpCount; ++k) {
            const char* op = kOps[k];
            if (op[1]) {
                op2[static_cast<uint8_t>(op[0]) | static_cast<uint8_t>(op[1]) << 8] = static_cast<uint8_t>(k + 1);
            } else {
                op1[static_cast<uint8_t>(op[0])] = static_cast<uint8_t>(k + 1);
                cls[static_cast<uint8_t>(op[0])] = C_OP;
            }
        }
        for (int c = 0; c < 256; ++c)  // the first character of a two-character operator is also an operator here
            if (cls[c] == C_OTHER)
                for (int d = 0; d < 256; ++d)
                    if (op2[c | d << 8]) cls[c] = C_OP;
        std::fill(std::begin(keyword), std::end(keyword), -1);
        for (int k = 0; k < static_cast<int>(sizeof kKeywords / sizeof kKeywords[0]); ++k) {
            const char* w = kKeywords[k];
            size_t len = strlen(w);
            int h = keyword_hash(len, w[0], w[len - 1]);
            if (keyword[h] != -1) throw std::logic_error("keyword hash collision");
            keyword[h] = static_cast<int8_t>(k);
            keyword_len[h] = static_cast<uint8_t>(len);
        }
    }
    static int keyword_hash(size_t len, char first, char last) {
        return static_cast<int>((len + static_cast<uint8_t>(first) * 3 + static_cast<uint8_t>(last) * 17) & 63);
    }
};

static const Tables T;

static const double kPow10[23] = {1e0,  1e1,  1e2,  1e3,  1e4,  1e5,  1e6,  1e7,  1e8,  1e9,  1e10, 1e11,
                                  1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22};

[[noreturn]] static void fail(const char* what, uint32_t line) {
    throw std::runtime_error("line " + std::to_string(line) + ": " + what);
}

struct Lexed {
    std::vector<Tok> tokens;
    std::unique_ptr<char[]> arena;  // decoded strings; never initialised, only written
    uint32_t comments = 0;
    uint32_t lines = 0;
};

static inline uint32_t mask_eq(const char* p, char c) {
    __m256i v = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(p));
    return static_cast<uint32_t>(_mm256_movemask_epi8(_mm256_cmpeq_epi8(v, _mm256_set1_epi8(c))));
}

// Bit i is set when p[i] is an identifier character [A-Za-z0-9_].
static inline uint32_t ident_mask(const char* p) {
    __m256i v = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(p));
    __m256i t = _mm256_sub_epi8(_mm256_or_si256(v, _mm256_set1_epi8(0x20)), _mm256_set1_epi8('a'));
    __m256i alpha = _mm256_cmpeq_epi8(_mm256_min_epu8(t, _mm256_set1_epi8(25)), t);
    __m256i d = _mm256_sub_epi8(v, _mm256_set1_epi8('0'));
    __m256i digit = _mm256_cmpeq_epi8(_mm256_min_epu8(d, _mm256_set1_epi8(9)), d);
    __m256i under = _mm256_cmpeq_epi8(v, _mm256_set1_epi8('_'));
    return static_cast<uint32_t>(_mm256_movemask_epi8(_mm256_or_si256(_mm256_or_si256(alpha, digit), under)));
}

static void tokenize(const char* src, size_t n, Lexed& out) {
    std::vector<Tok>& toks = out.tokens;
    toks.reserve(n / 4);
    out.arena.reset(new char[n + PAD]);
    char* arena = out.arena.get();
    size_t arena_len = 0;
    uint32_t line = 1, comments = 0;
    const char* p = src;
    const char* end = src + n;
    for (;;) {
        switch (T.cls[static_cast<uint8_t>(*p)]) {
            case C_SPACE: {
                ++p;
                uint32_t m;
                while ((m = ~mask_eq(p, ' ')) == 0) p += 32;  // indentation
                p += __builtin_ctz(m);
                break;
            }
            case C_NEWLINE:
                ++line;
                ++p;
                break;
            case C_HASH: {
                uint32_t m;
                while ((m = mask_eq(p, '\n') | mask_eq(p, '\0')) == 0) p += 32;
                p += __builtin_ctz(m);
                ++comments;
                break;
            }
            case C_ALPHA: {
                const char* start = p;
                uint32_t m;
                while ((m = ~ident_mask(p)) == 0) p += 32;  // the zero padding ends the last identifier
                p += __builtin_ctz(m);
                uint32_t len = static_cast<uint32_t>(p - start);
                int h = Tables::keyword_hash(len, start[0], p[-1]);
                int k = T.keyword[h];
                bool kw = k >= 0 && T.keyword_len[h] == len && memcmp(kKeywords[k], start, len) == 0;
                Tok& t = toks.emplace_back();
                t.kind = kw ? K_KEYWORD : K_IDENT;
                t.op = kOpCount;
                t.line = line;
                t.text.off = static_cast<uint32_t>(start - src);
                t.text.len = len;
                break;
            }
            case C_DIGIT: {
                Tok& t = toks.emplace_back();
                t.op = kOpCount;
                t.line = line;
                const char* start = p;
                if (p[0] == '0' && p[1] == 'x') {
                    p += 2;
                    uint64_t v = 0;
                    const char* d0 = p;
                    while (T.hex[static_cast<uint8_t>(*p)]) {
                        uint8_t c = static_cast<uint8_t>(*p++);
                        v = v << 4 | (c <= '9' ? c - '0' : (c | 0x20) - 'a' + 10);
                    }
                    if (p == d0 || p - d0 > 15) {  // like int(text, 16): "0x" alone is an error; long ones take the slow path
                        int64_t w = 0;
                        auto [e, ec] = std::from_chars(d0, p, w, 16);
                        if (p == d0 || ec != std::errc() || e != p) fail("bad integer", line);
                        v = static_cast<uint64_t>(w);
                    }
                    t.kind = K_INT;
                    t.ival = static_cast<int64_t>(v);
                    break;
                }
                uint64_t m = 0;
                while (T.digit[static_cast<uint8_t>(*p)]) m = m * 10 + static_cast<uint8_t>(*p++ - '0');
                size_t nint = p - start;
                if (p[0] == '.' && T.digit[static_cast<uint8_t>(p[1])]) {
                    const char* f0 = ++p;
                    while (T.digit[static_cast<uint8_t>(*p)]) m = m * 10 + static_cast<uint8_t>(*p++ - '0');
                    size_t nfrac = p - f0;
                    t.kind = K_FLOAT;
                    if (nint + nfrac <= 19 && m <= (1ull << 53) && nfrac <= 22) {
                        t.fval = static_cast<double>(m) / kPow10[nfrac];
                    } else {
                        auto [e, ec] = std::from_chars(start, p, t.fval);
                        if (ec != std::errc() || e != p) fail("bad float", line);
                    }
                } else {
                    t.kind = K_INT;
                    if (nint <= 18) {
                        t.ival = static_cast<int64_t>(m);
                    } else {
                        auto [e, ec] = std::from_chars(start, p, t.ival);
                        if (ec != std::errc() || e != p) fail("bad integer", line);
                    }
                }
                break;
            }
            case C_QUOTE: {
                const char* run = ++p;
                uint32_t off = static_cast<uint32_t>(arena_len);
                for (;;) {
                    uint32_t m;
                    while ((m = mask_eq(p, '"') | mask_eq(p, '\\') | mask_eq(p, '\n') | mask_eq(p, '\0')) == 0) p += 32;
                    p += __builtin_ctz(m);
                    memcpy(arena + arena_len, run, p - run);
                    arena_len += p - run;
                    if (*p == '"') break;
                    if (*p != '\\' || p + 1 >= end) fail("unterminated string", line);
                    char c = p[1];
                    arena[arena_len++] = c == 'n' ? '\n' : c == 't' ? '\t' : c;
                    p += 2;
                    run = p;
                }
                ++p;
                Tok& t = toks.emplace_back();
                t.kind = K_STRING;
                t.op = kOpCount;
                t.line = line;
                t.text.off = off;
                t.text.len = static_cast<uint32_t>(arena_len - off);
                break;
            }
            case C_OP: {
                uint16_t pair;
                memcpy(&pair, p, 2);
                uint8_t op = T.op2[pair];
                if (op) {
                    p += 2;
                } else {
                    op = T.op1[static_cast<uint8_t>(*p)];
                    if (!op) fail("unexpected character", line);
                    ++p;
                }
                Tok& t = toks.emplace_back();
                t.kind = K_OP;
                t.op = static_cast<uint8_t>(op - 1);
                t.line = line;
                t.ival = 0;
                break;
            }
            case C_END:
                if (p >= end) {
                    out.comments = comments;
                    out.lines = line;
                    return;
                }
                fail("unexpected character", line);
            default: fail("unexpected character", line);
        }
    }
}

int main() {
    FILE* f = fopen("input.src", "rb");
    if (!f) {
        fprintf(stderr, "cannot open input.src\n");
        return 1;
    }
    fseek(f, 0, SEEK_END);
    size_t n = static_cast<size_t>(ftell(f));
    fseek(f, 0, SEEK_SET);
    std::unique_ptr<char[]> src(new char[n + PAD]);
    if (fread(src.get(), 1, n, f) != n) {
        fprintf(stderr, "cannot read input.src\n");
        return 1;
    }
    fclose(f);
    memset(src.get() + n, 0, PAD);

    Lexed lexed;
    tokenize(src.get(), n, lexed);

    // Branch-free: every token adds to one kind and one operator slot (non-operators to the extra last slot); literals of
    // other kinds add zero (float literals are never negative, so adding +0.0 changes nothing).
    long long counts[K_COUNT] = {};
    long long op_counts[kOpCount + 1] = {};
    int64_t int_sum = 0;
    double float_sum = 0.0;
    long long string_chars = 0;
    for (const Tok& t : lexed.tokens) {
        ++counts[t.kind];
        ++op_counts[t.op];
        int_sum += t.kind == K_INT ? t.ival : 0;
        float_sum += t.kind == K_FLOAT ? t.fval : 0.0;
        string_chars += t.kind == K_STRING ? t.text.len : 0;
    }
    printf("%zu chars, %u lines, %zu tokens, %u comments\n", n, lexed.lines, lexed.tokens.size(), lexed.comments);
    for (int k = 0; k < K_COUNT; ++k) printf("%-8s %lld\n", kKindNames[k], counts[k]);
    printf("int sum %lld, float sum %.3f, string chars %lld\n", static_cast<long long>(int_sum), float_sum, string_chars);
    int order[kOpCount];
    for (int k = 0; k < kOpCount; ++k) order[k] = k;
    std::sort(order, order + kOpCount, [](int a, int b) { return strcmp(kOps[a], kOps[b]) < 0; });
    for (int k : order)
        if (op_counts[k]) printf("op %-3s %lld\n", kOps[k], op_counts[k]);
    return 0;
}
