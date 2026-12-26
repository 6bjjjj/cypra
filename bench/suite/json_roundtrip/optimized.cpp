// json_roundtrip, tuned C++: the same parse / walk / print / re-parse / re-print rounds and the same output as ordinary.cpp.
// What the tuning changes:
//  - the document is a flat tape of 16-byte nodes in document order (container starts and ends, keys, scalars) instead of a
//    tree of variants and maps: no allocation per value, walking and printing are linear scans. Members stay in document
//    order; the generated document has sorted keys, so this is the order std::map gives.
//  - strings without escapes point into the source text; only strings with escapes are decoded, into a reused arena;
//  - AVX2 finds the end of whitespace runs, of strings, and the characters that need escaping, 32 bytes at a time;
//  - numbers: integers by hand; floats with at most 19 digits and |exponent| <= 22 by the exact fast path (Clinger),
//    others by std::from_chars; output: integers by hand, floats by std::to_chars (shortest round trip);
//  - all buffers (tape, arena, output) are allocated once and reused in every round.
#include <immintrin.h>

#include <algorithm>
#include <charconv>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <stdexcept>
#include <string>
#include <vector>

constexpr int ROUNDS = 3;
constexpr size_t PAD = 64;  // zero bytes after every text: the parser reads up to 32 bytes ahead and stops at '\0'

enum : uint32_t { T_NULL, T_TRUE, T_FALSE, T_INT, T_FLOAT, T_STR, T_KEY, T_ARR, T_ARR_END, T_OBJ, T_OBJ_END };

struct Node {
    uint32_t type;
    uint32_t len;
    union {
        int64_t i;
        double d;
        const char* s;
    };
};
static_assert(sizeof(Node) == 16);

[[noreturn]] static void fail(const char* what, size_t pos) {
    throw std::runtime_error(std::string(what) + " at position " + std::to_string(pos));
}

static const double kPow10[23] = {1e0,  1e1,  1e2,  1e3,  1e4,  1e5,  1e6,  1e7,  1e8,  1e9,  1e10, 1e11,
                                  1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22};

static inline uint32_t hex_digit(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    c |= 0x20;
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    return 0x100;
}

class Parser {
public:
    std::vector<Node> tape;
    std::vector<char> arena;

    void parse(const char* text, size_t size) {  // text[size .. size + PAD) must be zero
        begin_ = text;
        p_ = text;
        end_ = text + size;
        tape.clear();
        if (tape.capacity() < size / 4) tape.reserve(size / 4);
        if (arena.size() < size + PAD) arena.resize(size + PAD);
        out_ = arena.data();
        value();
        ws();
        if (p_ != end_) fail("extra data", p_ - begin_);
    }

private:
    const char* begin_ = nullptr;
    const char* p_ = nullptr;
    const char* end_ = nullptr;
    char* out_ = nullptr;

    void push(uint32_t type, int64_t i = 0) {
        Node& n = tape.emplace_back();
        n.type = type;
        n.len = 0;
        n.i = i;
    }

    void ws() {
        if (static_cast<unsigned char>(*p_) > ' ') return;
        for (;;) {
            __m256i v = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(p_));
            __m256i w = _mm256_or_si256(_mm256_or_si256(_mm256_cmpeq_epi8(v, _mm256_set1_epi8(' ')), _mm256_cmpeq_epi8(v, _mm256_set1_epi8('\n'))),
                                        _mm256_or_si256(_mm256_cmpeq_epi8(v, _mm256_set1_epi8('\t')), _mm256_cmpeq_epi8(v, _mm256_set1_epi8('\r'))));
            uint32_t other = ~static_cast<uint32_t>(_mm256_movemask_epi8(w));
            if (other) {
                p_ += __builtin_ctz(other);
                return;
            }
            p_ += 32;
        }
    }

    void value() {
        ws();
        switch (*p_) {
            case '{': object(); return;
            case '[': array(); return;
            case '"': string(T_STR); return;
            case 't':
                if (memcmp(p_, "true", 4)) fail("expected true", p_ - begin_);
                p_ += 4;
                push(T_TRUE);
                return;
            case 'f':
                if (memcmp(p_, "false", 5)) fail("expected false", p_ - begin_);
                p_ += 5;
                push(T_FALSE);
                return;
            case 'n':
                if (memcmp(p_, "null", 4)) fail("expected null", p_ - begin_);
                p_ += 4;
                push(T_NULL);
                return;
            case '\0': fail("unexpected end", p_ - begin_);
            default: number();
        }
    }

    void object() {
        ++p_;
        push(T_OBJ);
        ws();
        if (*p_ == '}') {
            ++p_;
            push(T_OBJ_END);
            return;
        }
        for (;;) {
            ws();
            if (*p_ != '"') fail("expected a key", p_ - begin_);
            string(T_KEY);
            ws();
            if (*p_ != ':') fail("expected ':'", p_ - begin_);
            ++p_;
            value();
            ws();
            char c = *p_++;
            if (c == '}') break;
            if (c != ',') fail("expected ',' or '}'", p_ - 1 - begin_);
        }
        push(T_OBJ_END);
    }

    void array() {
        ++p_;
        push(T_ARR);
        ws();
        if (*p_ == ']') {
            ++p_;
            push(T_ARR_END);
            return;
        }
        for (;;) {
            value();
            ws();
            char c = *p_++;
            if (c == ']') break;
            if (c != ',') fail("expected ',' or ']'", p_ - 1 - begin_);
        }
        push(T_ARR_END);
    }

    // Moves p_ to the first '"', '\\' or control character (the zero padding stops it).
    void scan_string() {
        const __m256i quote = _mm256_set1_epi8('"'), slash = _mm256_set1_epi8('\\'), low = _mm256_set1_epi8(0x1F);
        for (;;) {
            __m256i v = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(p_));
            __m256i m = _mm256_or_si256(_mm256_or_si256(_mm256_cmpeq_epi8(v, quote), _mm256_cmpeq_epi8(v, slash)),
                                        _mm256_cmpeq_epi8(_mm256_min_epu8(v, low), v));
            uint32_t mask = static_cast<uint32_t>(_mm256_movemask_epi8(m));
            if (mask) {
                p_ += __builtin_ctz(mask);
                return;
            }
            p_ += 32;
        }
    }

    uint32_t hex4(const char* at) {
        uint32_t code = 0;
        for (int k = 0; k < 4; ++k) code = code << 4 | hex_digit(at[k]);
        if (code > 0xFFFF) fail("bad \\u escape", at - begin_);
        return code;
    }

    void string(uint32_t type) {
        const char* start = ++p_;
        scan_string();
        if (*p_ == '"') {  // no escapes: the node points into the text
            Node& n = tape.emplace_back();
            n.type = type;
            n.len = static_cast<uint32_t>(p_ - start);
            n.s = start;
            ++p_;
            return;
        }
        char* out = out_;
        char* o = out;
        const char* run = start;
        for (;;) {
            memcpy(o, run, p_ - run);
            o += p_ - run;
            char c = *p_;
            if (c == '"') break;
            if (c != '\\') fail(p_ >= end_ ? "unterminated string" : "control character in string", p_ - begin_);
            char e = p_[1];
            p_ += 2;
            switch (e) {
                case '"': *o++ = '"'; break;
                case '\\': *o++ = '\\'; break;
                case '/': *o++ = '/'; break;
                case 'b': *o++ = '\b'; break;
                case 'f': *o++ = '\f'; break;
                case 'n': *o++ = '\n'; break;
                case 'r': *o++ = '\r'; break;
                case 't': *o++ = '\t'; break;
                case 'u': {
                    uint32_t code = hex4(p_);
                    p_ += 4;
                    if (code >= 0xD800 && code < 0xDC00 && p_[0] == '\\' && p_[1] == 'u') {
                        uint32_t lo = hex4(p_ + 2);
                        if (lo >= 0xDC00 && lo < 0xE000) {
                            code = 0x10000 + ((code - 0xD800) << 10) + (lo - 0xDC00);
                            p_ += 6;
                        }
                    }
                    if (code < 0x80) {
                        *o++ = static_cast<char>(code);
                    } else if (code < 0x800) {
                        *o++ = static_cast<char>(0xC0 | code >> 6);
                        *o++ = static_cast<char>(0x80 | (code & 0x3F));
                    } else if (code < 0x10000) {
                        *o++ = static_cast<char>(0xE0 | code >> 12);
                        *o++ = static_cast<char>(0x80 | (code >> 6 & 0x3F));
                        *o++ = static_cast<char>(0x80 | (code & 0x3F));
                    } else {
                        *o++ = static_cast<char>(0xF0 | code >> 18);
                        *o++ = static_cast<char>(0x80 | (code >> 12 & 0x3F));
                        *o++ = static_cast<char>(0x80 | (code >> 6 & 0x3F));
                        *o++ = static_cast<char>(0x80 | (code & 0x3F));
                    }
                    break;
                }
                default: fail("bad escape", p_ - 1 - begin_);
            }
            run = p_;
            scan_string();
        }
        Node& n = tape.emplace_back();
        n.type = type;
        n.len = static_cast<uint32_t>(o - out);
        n.s = out;
        out_ = o;
        ++p_;
    }

    static bool digit(char c) { return static_cast<unsigned char>(c - '0') < 10; }

    void number() {
        const char* start = p_;
        bool neg = *p_ == '-';
        p_ += neg;
        const char* d0 = p_;
        uint64_t m = 0;
        while (digit(*p_)) m = m * 10 + (*p_++ - '0');
        size_t nint = p_ - d0;
        if (nint == 0) fail("expected a digit", p_ - begin_);
        bool is_float = false;
        size_t nfrac = 0;
        if (*p_ == '.') {
            is_float = true;
            const char* f0 = ++p_;
            while (digit(*p_)) m = m * 10 + (*p_++ - '0');
            nfrac = p_ - f0;
            if (nfrac == 0) fail("expected a digit", p_ - begin_);
        }
        int exp = 0;
        if ((*p_ | 0x20) == 'e') {
            is_float = true;
            ++p_;
            bool eneg = *p_ == '-';
            if (*p_ == '-' || *p_ == '+') ++p_;
            const char* e0 = p_;
            while (digit(*p_)) {
                if (exp < 100000) exp = exp * 10 + (*p_ - '0');
                ++p_;
            }
            if (p_ == e0) fail("expected a digit", p_ - begin_);
            if (eneg) exp = -exp;
        }
        if (!is_float) {
            if (nint <= 18) {
                push(T_INT, neg ? -static_cast<int64_t>(m) : static_cast<int64_t>(m));
                return;
            }
            int64_t n = 0;
            auto [end, ec] = std::from_chars(start, p_, n);
            if (ec != std::errc() || end != p_) fail("bad number", start - begin_);
            push(T_INT, n);
            return;
        }
        Node& node = tape.emplace_back();
        node.type = T_FLOAT;
        node.len = 0;
        int e10 = exp - static_cast<int>(nfrac);
        if (nint + nfrac <= 19 && m <= (1ull << 53) && e10 >= -22 && e10 <= 22) {
            double d = static_cast<double>(m);
            d = e10 < 0 ? d / kPow10[-e10] : d * kPow10[e10];
            node.d = neg ? -d : d;
            return;
        }
        auto [end, ec] = std::from_chars(start, p_, node.d);
        if (ec != std::errc() || end != p_) fail("bad number", start - begin_);
    }
};

class Output {
public:
    char* data() { return buf_.data(); }
    size_t size() const { return len_; }

    void print(const std::vector<Node>& tape) {
        len_ = 0;
        bool comma = false;
        for (const Node& n : tape) {
            room(6 * static_cast<size_t>(n.len) + 64);
            char* o = buf_.data() + len_;
            switch (n.type) {
                case T_OBJ_END: *o++ = '}'; comma = true; break;
                case T_ARR_END: *o++ = ']'; comma = true; break;
                default:
                    if (comma) *o++ = ',';
                    switch (n.type) {
                        case T_OBJ: *o++ = '{'; comma = false; break;
                        case T_ARR: *o++ = '['; comma = false; break;
                        case T_KEY:
                            o = put_string(o, n.s, n.len);
                            *o++ = ':';
                            comma = false;
                            break;
                        case T_STR: o = put_string(o, n.s, n.len); comma = true; break;
                        case T_INT: o = put_int(o, n.i); comma = true; break;
                        case T_FLOAT: o = std::to_chars(o, o + 32, n.d).ptr; comma = true; break;
                        case T_TRUE: memcpy(o, "true", 4); o += 4; comma = true; break;
                        case T_FALSE: memcpy(o, "false", 5); o += 5; comma = true; break;
                        case T_NULL: memcpy(o, "null", 4); o += 4; comma = true; break;
                    }
            }
            len_ = o - buf_.data();
        }
        room(PAD);
        memset(buf_.data() + len_, 0, PAD);
    }

private:
    std::vector<char> buf_ = std::vector<char>(1 << 20);
    size_t len_ = 0;

    void room(size_t n) {
        if (buf_.size() - len_ < n) buf_.resize(std::max(buf_.size() * 2, len_ + n));
    }

    static char* put_int(char* o, int64_t v) {
        static const char pairs[] =
            "0001020304050607080910111213141516171819202122232425262728293031323334353637383940414243444546474849"
            "5051525354555657585960616263646566676869707172737475767778798081828384858687888990919293949596979899";
        uint64_t u = static_cast<uint64_t>(v);
        if (v < 0) {
            *o++ = '-';
            u = 0 - u;
        }
        char tmp[24];
        char* t = tmp + sizeof tmp;
        while (u >= 100) {
            t -= 2;
            memcpy(t, pairs + 2 * (u % 100), 2);
            u /= 100;
        }
        if (u >= 10) {
            t -= 2;
            memcpy(t, pairs + 2 * u, 2);
        } else {
            *--t = static_cast<char>('0' + u);
        }
        size_t n = tmp + sizeof tmp - t;
        memcpy(o, t, n);
        return o + n;
    }

    static char* put_u_escape(char* o, uint32_t code) {
        static const char hex[] = "0123456789abcdef";
        o[0] = '\\';
        o[1] = 'u';
        o[2] = hex[code >> 12 & 15];
        o[3] = hex[code >> 8 & 15];
        o[4] = hex[code >> 4 & 15];
        o[5] = hex[code & 15];
        return o + 6;
    }

    // Needs room for 6 * len + 34 bytes: a full 32-byte block is stored before it is known how much of it is kept.
    static char* put_string(char* o, const char* s, uint32_t len) {
        const char* e = s + len;
        *o++ = '"';
        const __m256i lo = _mm256_set1_epi8(0x1F), hi = _mm256_set1_epi8(0x7F);
        const __m256i quote = _mm256_set1_epi8('"'), slash = _mm256_set1_epi8('\\');
        while (s < e) {
            if (e - s >= 32) {
                __m256i v = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(s));
                _mm256_storeu_si256(reinterpret_cast<__m256i*>(o), v);
                __m256i ok = _mm256_and_si256(_mm256_cmpgt_epi8(v, lo), _mm256_cmpgt_epi8(hi, v));
                __m256i bad = _mm256_or_si256(_mm256_cmpeq_epi8(v, quote), _mm256_cmpeq_epi8(v, slash));
                uint32_t mask = ~static_cast<uint32_t>(_mm256_movemask_epi8(ok)) | static_cast<uint32_t>(_mm256_movemask_epi8(bad));
                if (!mask) {
                    s += 32;
                    o += 32;
                    continue;
                }
                uint32_t k = __builtin_ctz(mask);
                s += k;
                o += k;
            } else {
                unsigned char c = *s;
                if (c >= 0x20 && c < 0x7F && c != '"' && c != '\\') {
                    *o++ = static_cast<char>(c);
                    ++s;
                    continue;
                }
            }
            unsigned char c = *s;
            switch (c) {
                case '"': o[0] = '\\'; o[1] = '"'; o += 2; ++s; continue;
                case '\\': o[0] = '\\'; o[1] = '\\'; o += 2; ++s; continue;
                case '\n': o[0] = '\\'; o[1] = 'n'; o += 2; ++s; continue;
                case '\r': o[0] = '\\'; o[1] = 'r'; o += 2; ++s; continue;
                case '\t': o[0] = '\\'; o[1] = 't'; o += 2; ++s; continue;
                case '\b': o[0] = '\\'; o[1] = 'b'; o += 2; ++s; continue;
                case '\f': o[0] = '\\'; o[1] = 'f'; o += 2; ++s; continue;
            }
            uint32_t code;
            if (c < 0x80) {
                code = c;
                s += 1;
            } else if (c < 0xE0) {
                code = (c & 0x1F) << 6 | (s[1] & 0x3F);
                s += 2;
            } else if (c < 0xF0) {
                code = (c & 0x0F) << 12 | (s[1] & 0x3F) << 6 | (s[2] & 0x3F);
                s += 3;
            } else {
                code = (c & 0x07) << 18 | (s[1] & 0x3F) << 12 | (s[2] & 0x3F) << 6 | (s[3] & 0x3F);
                s += 4;
            }
            if (code < 0x10000) {
                o = put_u_escape(o, code);
            } else {
                code -= 0x10000;
                o = put_u_escape(o, 0xD800 + (code >> 10));
                o = put_u_escape(o, 0xDC00 + (code & 0x3FF));
            }
        }
        *o++ = '"';
        return o;
    }
};

struct Stats {
    long long objects = 0, arrays = 0, strings = 0, numbers = 0, bools = 0, nulls = 0;
    double total = 0.0;
};

static Stats walk(const std::vector<Node>& tape) {
    Stats s;
    for (const Node& n : tape) {
        switch (n.type) {
            case T_OBJ: ++s.objects; break;
            case T_ARR: ++s.arrays; break;
            case T_STR: ++s.strings; break;
            case T_INT: ++s.numbers; s.total += static_cast<double>(n.i); break;
            case T_FLOAT: ++s.numbers; s.total += n.d; break;
            case T_TRUE:
            case T_FALSE: ++s.bools; break;
            case T_NULL: ++s.nulls; break;
        }
    }
    return s;
}

int main() {
    FILE* f = fopen("input.json", "rb");
    if (!f) {
        fprintf(stderr, "cannot open input.json\n");
        return 1;
    }
    fseek(f, 0, SEEK_END);
    size_t size = static_cast<size_t>(ftell(f));
    fseek(f, 0, SEEK_SET);
    std::vector<char> text(size + PAD, 0);
    if (fread(text.data(), 1, size, f) != size) {
        fprintf(stderr, "cannot read input.json\n");
        return 1;
    }
    fclose(f);

    Parser parser;
    Output compact, again;
    Stats stats;
    long long total_length = 0;
    for (int round = 0; round < ROUNDS; ++round) {
        parser.parse(text.data(), size);
        stats = walk(parser.tape);
        compact.print(parser.tape);
        parser.parse(compact.data(), compact.size());
        again.print(parser.tape);
        if (again.size() != compact.size() || memcmp(again.data(), compact.data(), compact.size()) != 0) {
            fprintf(stderr, "the second round trip changed the document\n");
            return 1;
        }
        total_length += static_cast<long long>(compact.size());
    }
    long long values = stats.objects + stats.arrays + stats.strings + stats.numbers + stats.bools + stats.nulls;
    size_t n = compact.size();
    printf("input %zu chars, %d rounds\n", size, ROUNDS);
    printf("values %lld: objects %lld, arrays %lld, strings %lld, numbers %lld, bools %lld, nulls %lld\n", values,
           stats.objects, stats.arrays, stats.strings, stats.numbers, stats.bools, stats.nulls);
    printf("sum of numbers %.3f\n", stats.total);
    printf("compact length %zu, all rounds %lld\n", n, total_length);
    printf("head %.*s\n", static_cast<int>(n < 72 ? n : 72), compact.data());
    printf("tail %.*s\n", static_cast<int>(n < 72 ? n : 72), compact.data() + n - (n < 72 ? n : 72));
    return 0;
}
