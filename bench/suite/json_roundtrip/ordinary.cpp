// json_roundtrip: a hand-written JSON parser and printer (ordinary modern C++).
// Reads input.json, then ROUNDS times: parse it, count the values and add up the numbers, print the document again
// compactly, parse that text and print it once more. Both compact texts must be equal. The printer escapes like Python's
// json.dumps(ensure_ascii=True), so the compact text is pure ASCII.
#include <algorithm>
#include <charconv>
#include <cstdint>
#include <format>
#include <fstream>
#include <iostream>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>
#include <string_view>
#include <variant>
#include <vector>

constexpr int ROUNDS = 3;

struct Value;
using Array = std::vector<Value>;
using Object = std::map<std::string, Value>;

struct Value {
    std::variant<std::nullptr_t, bool, int64_t, double, std::string, Array, Object> data;
};

template <class... Ts>
struct Overloaded : Ts... {
    using Ts::operator()...;
};

class ParseError : public std::runtime_error {
public:
    using std::runtime_error::runtime_error;
};

class Parser {
public:
    explicit Parser(std::string_view text) : text_(text) {}

    Value parse() {
        Value value = parse_value();
        skip_whitespace();
        if (pos_ != text_.size()) fail("extra data");
        return value;
    }

private:
    std::string_view text_;
    size_t pos_ = 0;

    [[noreturn]] void fail(const std::string& what) const {
        throw ParseError(what + " at position " + std::to_string(pos_));
    }

    char peek() const { return pos_ < text_.size() ? text_[pos_] : '\0'; }

    void skip_whitespace() {
        while (pos_ < text_.size()) {
            char c = text_[pos_];
            if (c != ' ' && c != '\t' && c != '\n' && c != '\r') break;
            ++pos_;
        }
    }

    Value parse_value() {
        skip_whitespace();
        switch (peek()) {
            case '{': return parse_object();
            case '[': return parse_array();
            case '"': return Value{parse_string()};
            case 't': literal("true"); return Value{true};
            case 'f': literal("false"); return Value{false};
            case 'n': literal("null"); return Value{nullptr};
            case '\0': fail("unexpected end");
            default: return parse_number();
        }
    }

    void literal(std::string_view word) {
        if (text_.substr(pos_, word.size()) != word) fail("expected " + std::string(word));
        pos_ += word.size();
    }

    Value parse_object() {
        ++pos_;
        Object fields;
        skip_whitespace();
        if (peek() == '}') {
            ++pos_;
            return Value{std::move(fields)};
        }
        while (true) {
            skip_whitespace();
            if (peek() != '"') fail("expected a key");
            std::string key = parse_string();
            skip_whitespace();
            if (peek() != ':') fail("expected ':'");
            ++pos_;
            fields[std::move(key)] = parse_value();
            skip_whitespace();
            char c = peek();
            ++pos_;
            if (c == '}') return Value{std::move(fields)};
            if (c != ',') fail("expected ',' or '}'");
        }
    }

    Value parse_array() {
        ++pos_;
        Array items;
        skip_whitespace();
        if (peek() == ']') {
            ++pos_;
            return Value{std::move(items)};
        }
        while (true) {
            items.push_back(parse_value());
            skip_whitespace();
            char c = peek();
            ++pos_;
            if (c == ']') return Value{std::move(items)};
            if (c != ',') fail("expected ',' or ']'");
        }
    }

    std::string parse_string() {
        ++pos_;
        std::string result;
        size_t start = pos_;
        while (true) {
            if (pos_ >= text_.size()) fail("unterminated string");
            char c = text_[pos_];
            if (c == '"') break;
            if (c == '\\') {
                result.append(text_, start, pos_ - start);
                parse_escape(result);
                start = pos_;
            } else if (static_cast<unsigned char>(c) < 0x20) {
                fail("control character in string");
            } else {
                ++pos_;
            }
        }
        result.append(text_, start, pos_ - start);
        ++pos_;
        return result;
    }

    unsigned hex4(size_t at) const {
        unsigned code = 0;
        auto [end, ec] = std::from_chars(text_.data() + at, text_.data() + std::min(at + 4, text_.size()), code, 16);
        if (ec != std::errc() || end != text_.data() + at + 4) fail("bad \\u escape");
        return code;
    }

    void parse_escape(std::string& out) {
        if (pos_ + 1 >= text_.size()) fail("unterminated string");
        char c = text_[pos_ + 1];
        pos_ += 2;
        switch (c) {
            case '"': out += '"'; return;
            case '\\': out += '\\'; return;
            case '/': out += '/'; return;
            case 'b': out += '\b'; return;
            case 'f': out += '\f'; return;
            case 'n': out += '\n'; return;
            case 'r': out += '\r'; return;
            case 't': out += '\t'; return;
            case 'u': break;
            default: fail("bad escape");
        }
        unsigned code = hex4(pos_);
        pos_ += 4;
        if (code >= 0xD800 && code < 0xDC00 && text_.substr(pos_, 2) == "\\u") {
            unsigned low = hex4(pos_ + 2);
            if (low >= 0xDC00 && low < 0xE000) {
                code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
                pos_ += 6;
            }
        }
        append_utf8(out, code);
    }

    static void append_utf8(std::string& out, unsigned code) {
        if (code < 0x80) {
            out += static_cast<char>(code);
        } else if (code < 0x800) {
            out += static_cast<char>(0xC0 | (code >> 6));
            out += static_cast<char>(0x80 | (code & 0x3F));
        } else if (code < 0x10000) {
            out += static_cast<char>(0xE0 | (code >> 12));
            out += static_cast<char>(0x80 | ((code >> 6) & 0x3F));
            out += static_cast<char>(0x80 | (code & 0x3F));
        } else {
            out += static_cast<char>(0xF0 | (code >> 18));
            out += static_cast<char>(0x80 | ((code >> 12) & 0x3F));
            out += static_cast<char>(0x80 | ((code >> 6) & 0x3F));
            out += static_cast<char>(0x80 | (code & 0x3F));
        }
    }

    static bool is_digit(char c) { return c >= '0' && c <= '9'; }

    void digits() {
        size_t start = pos_;
        while (pos_ < text_.size() && is_digit(text_[pos_])) ++pos_;
        if (pos_ == start) fail("expected a digit");
    }

    Value parse_number() {
        size_t start = pos_;
        if (peek() == '-') ++pos_;
        digits();
        bool is_float = false;
        if (peek() == '.') {
            is_float = true;
            ++pos_;
            digits();
        }
        if (peek() == 'e' || peek() == 'E') {
            is_float = true;
            ++pos_;
            if (peek() == '+' || peek() == '-') ++pos_;
            digits();
        }
        const char* first = text_.data() + start;
        const char* last = text_.data() + pos_;
        if (is_float) {
            double x = 0;
            auto [end, ec] = std::from_chars(first, last, x);
            if (ec != std::errc() || end != last) fail("bad number");
            return Value{x};
        }
        int64_t n = 0;
        auto [end, ec] = std::from_chars(first, last, n);
        if (ec != std::errc() || end != last) fail("bad number");
        return Value{n};
    }
};

void append_escaped(std::string& out, unsigned code) {
    switch (code) {
        case '"': out += "\\\""; return;
        case '\\': out += "\\\\"; return;
        case '\n': out += "\\n"; return;
        case '\r': out += "\\r"; return;
        case '\t': out += "\\t"; return;
        case '\b': out += "\\b"; return;
        case '\f': out += "\\f"; return;
    }
    if (code < 0x10000) {
        out += std::format("\\u{:04x}", code);
    } else {
        code -= 0x10000;
        out += std::format("\\u{:04x}\\u{:04x}", 0xD800 + (code >> 10), 0xDC00 + (code & 0x3FF));
    }
}

// Decodes the UTF-8 sequence that starts at s[i] and moves i past it.
unsigned decode_utf8(const std::string& s, size_t& i) {
    unsigned char c = s[i];
    int extra = c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : 0;
    unsigned code = extra == 0 ? c : c & (0x3F >> extra);
    for (int k = 1; k <= extra; ++k) code = (code << 6) | (static_cast<unsigned char>(s[i + k]) & 0x3F);
    i += extra + 1;
    return code;
}

void dump_string(const std::string& s, std::string& out) {
    out += '"';
    size_t start = 0;
    size_t i = 0;
    while (i < s.size()) {
        unsigned char c = s[i];
        if (c < 0x20 || c > 0x7E || c == '"' || c == '\\') {
            out.append(s, start, i - start);
            unsigned code = decode_utf8(s, i);
            append_escaped(out, code);
            start = i;
        } else {
            ++i;
        }
    }
    out.append(s, start, s.size() - start);
    out += '"';
}

void dump(const Value& value, std::string& out) {
    std::visit(Overloaded{
                   [&](std::nullptr_t) { out += "null"; },
                   [&](bool b) { out += b ? "true" : "false"; },
                   [&](int64_t n) { out += std::to_string(n); },
                   [&](double x) {
                       char buf[32];
                       auto [end, ec] = std::to_chars(buf, buf + sizeof buf, x);
                       out.append(buf, end);
                   },
                   [&](const std::string& s) { dump_string(s, out); },
                   [&](const Array& items) {
                       out += '[';
                       bool first = true;
                       for (const Value& item : items) {
                           if (!first) out += ',';
                           first = false;
                           dump(item, out);
                       }
                       out += ']';
                   },
                   [&](const Object& fields) {
                       out += '{';
                       bool first = true;
                       for (const auto& [key, item] : fields) {
                           if (!first) out += ',';
                           first = false;
                           dump_string(key, out);
                           out += ':';
                           dump(item, out);
                       }
                       out += '}';
                   },
               },
               value.data);
}

std::string to_json(const Value& value) {
    std::string out;
    dump(value, out);
    return out;
}

struct Stats {
    long long objects = 0, arrays = 0, strings = 0, numbers = 0, bools = 0, nulls = 0;
    double total = 0.0;
};

void walk(const Value& value, Stats& stats) {
    std::visit(Overloaded{
                   [&](std::nullptr_t) { ++stats.nulls; },
                   [&](bool) { ++stats.bools; },
                   [&](int64_t n) {
                       ++stats.numbers;
                       stats.total += static_cast<double>(n);
                   },
                   [&](double x) {
                       ++stats.numbers;
                       stats.total += x;
                   },
                   [&](const std::string&) { ++stats.strings; },
                   [&](const Array& items) {
                       ++stats.arrays;
                       for (const Value& item : items) walk(item, stats);
                   },
                   [&](const Object& fields) {
                       ++stats.objects;
                       for (const auto& [key, item] : fields) walk(item, stats);
                   },
               },
               value.data);
}

int main() {
    std::ifstream file("input.json", std::ios::binary);
    if (!file) {
        std::cerr << "cannot open input.json\n";
        return 1;
    }
    std::stringstream buffer;
    buffer << file.rdbuf();
    const std::string text = buffer.str();

    long long total_length = 0;
    Stats stats;
    std::string compact;
    for (int round = 0; round < ROUNDS; ++round) {
        Value doc = Parser(text).parse();
        stats = Stats{};
        walk(doc, stats);
        compact = to_json(doc);
        std::string again = to_json(Parser(compact).parse());
        if (again != compact) throw std::runtime_error("the second round trip changed the document");
        total_length += static_cast<long long>(compact.size());
    }
    long long values = stats.objects + stats.arrays + stats.strings + stats.numbers + stats.bools + stats.nulls;
    std::cout << std::format("input {} chars, {} rounds\n", text.size(), ROUNDS);
    std::cout << std::format("values {}: objects {}, arrays {}, strings {}, numbers {}, bools {}, nulls {}\n", values,
                             stats.objects, stats.arrays, stats.strings, stats.numbers, stats.bools, stats.nulls);
    std::cout << std::format("sum of numbers {:.3f}\n", stats.total);
    std::cout << std::format("compact length {}, all rounds {}\n", compact.size(), total_length);
    std::cout << std::format("head {}\n", compact.substr(0, 72));
    std::cout << std::format("tail {}\n", compact.substr(compact.size() - std::min<size_t>(72, compact.size())));
    return 0;
}
