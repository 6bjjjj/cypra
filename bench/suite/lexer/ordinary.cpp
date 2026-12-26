// lexer: tokenises a generated source text (input.src) of a small language and counts the tokens by kind (ordinary C++).
// Identifiers, keywords, integers (decimal or 0x hex), floats, strings with backslash escapes, operators of one or two
// characters; comments run from '#' to the end of the line and are counted but not kept. Then it adds up the values of
// the integer and float literals, the lengths of the decoded strings, and counts every operator.
#include <array>
#include <cctype>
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
#include <unordered_map>
#include <unordered_set>
#include <vector>

enum class Kind { Ident, Keyword, Int, Float, String, Op };
constexpr std::array<const char*, 6> kKindNames = {"ident", "keyword", "int", "float", "string", "op"};

struct Token {
    Kind kind;
    std::string text;
    int line;
};

struct LexResult {
    std::vector<Token> tokens;
    int comments = 0;
    int lines = 0;
};

class LexError : public std::runtime_error {
public:
    using std::runtime_error::runtime_error;
};

const std::unordered_set<std::string_view> kKeywords = {"fn",  "let",   "if",   "else", "while", "for",      "in",
                                                         "return", "true", "false", "null", "and", "or", "not",
                                                         "break", "continue", "struct"};
const std::unordered_set<std::string_view> kOperators = {"==", "!=", "<=", ">=", "&&", "||", "->", "+=", "-=", "*=", "/=", "::",
                                                          "+",  "-",  "*",  "/",  "%",  "<",  ">",  "=",  "!",  "&",  "|",  "^",
                                                          "~",  "(",  ")",  "{",  "}",  "[",  "]",  ",",  ";",  ".",  ":"};

char unescape(char c) {
    switch (c) {
        case 'n': return '\n';
        case 't': return '\t';
        default: return c;  // \" \\ and unknown escapes stand for the character itself
    }
}

LexResult tokenize(const std::string& src) {
    LexResult result;
    std::vector<Token>& tokens = result.tokens;
    int line = 1;
    const size_t n = src.size();
    const std::string_view view(src);
    size_t i = 0;
    while (i < n) {
        const char c = src[i];
        if (c == '\n') {
            ++line;
            ++i;
        } else if (c == ' ' || c == '\t' || c == '\r') {
            ++i;
        } else if (c == '#') {
            size_t end = src.find('\n', i);
            i = end == std::string::npos ? n : end;
            ++result.comments;
        } else if (std::isalpha(static_cast<unsigned char>(c)) || c == '_') {
            size_t start = i++;
            while (i < n && (std::isalnum(static_cast<unsigned char>(src[i])) || src[i] == '_')) ++i;
            std::string word = src.substr(start, i - start);
            Kind kind = kKeywords.contains(word) ? Kind::Keyword : Kind::Ident;
            tokens.push_back({kind, std::move(word), line});
        } else if (std::isdigit(static_cast<unsigned char>(c))) {
            size_t start = i;
            if (view.substr(i, 2) == "0x") {
                i += 2;
                while (i < n && std::isxdigit(static_cast<unsigned char>(src[i]))) ++i;
                tokens.push_back({Kind::Int, src.substr(start, i - start), line});
            } else {
                while (i < n && std::isdigit(static_cast<unsigned char>(src[i]))) ++i;
                if (i + 1 < n && src[i] == '.' && std::isdigit(static_cast<unsigned char>(src[i + 1]))) {
                    ++i;
                    while (i < n && std::isdigit(static_cast<unsigned char>(src[i]))) ++i;
                    tokens.push_back({Kind::Float, src.substr(start, i - start), line});
                } else {
                    tokens.push_back({Kind::Int, src.substr(start, i - start), line});
                }
            }
        } else if (c == '"') {
            ++i;
            size_t start = i;
            std::string value;
            while (true) {
                if (i >= n || src[i] == '\n') throw LexError(std::format("line {}: unterminated string", line));
                char ch = src[i];
                if (ch == '"') break;
                if (ch == '\\') {
                    value.append(src, start, i - start);
                    value += unescape(src[i + 1]);
                    i += 2;
                    start = i;
                } else {
                    ++i;
                }
            }
            value.append(src, start, i - start);
            ++i;
            tokens.push_back({Kind::String, std::move(value), line});
        } else if (kOperators.contains(view.substr(i, 2))) {
            tokens.push_back({Kind::Op, src.substr(i, 2), line});
            i += 2;
        } else if (kOperators.contains(view.substr(i, 1))) {
            tokens.push_back({Kind::Op, src.substr(i, 1), line});
            ++i;
        } else {
            throw LexError(std::format("line {}: unexpected character '{}'", line, c));
        }
    }
    result.lines = line;
    return result;
}

std::string read_file(const std::string& path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) throw std::runtime_error("cannot open " + path);
    std::stringstream buffer;
    buffer << in.rdbuf();
    return buffer.str();
}

int64_t parse_int(const std::string& text) {
    int64_t value = 0;
    const bool hex = text.starts_with("0x");
    const char* first = text.data() + (hex ? 2 : 0);
    auto [end, ec] = std::from_chars(first, text.data() + text.size(), value, hex ? 16 : 10);
    if (ec != std::errc() || end != text.data() + text.size()) throw std::runtime_error("bad integer " + text);
    return value;
}

double parse_float(const std::string& text) {
    double value = 0;
    auto [end, ec] = std::from_chars(text.data(), text.data() + text.size(), value);
    if (ec != std::errc() || end != text.data() + text.size()) throw std::runtime_error("bad float " + text);
    return value;
}

int main() {
    const std::string src = read_file("input.src");
    const LexResult result = tokenize(src);
    std::array<long long, 6> counts{};
    std::unordered_map<std::string, long long> operators;
    int64_t int_sum = 0;
    double float_sum = 0.0;
    long long string_chars = 0;
    for (const Token& token : result.tokens) {
        ++counts[static_cast<size_t>(token.kind)];
        switch (token.kind) {
            case Kind::Op: ++operators[token.text]; break;
            case Kind::Int: int_sum += parse_int(token.text); break;
            case Kind::Float: float_sum += parse_float(token.text); break;
            case Kind::String: string_chars += static_cast<long long>(token.text.size()); break;
            default: break;
        }
    }
    std::cout << std::format("{} chars, {} lines, {} tokens, {} comments\n", src.size(), result.lines, result.tokens.size(),
                             result.comments);
    for (size_t k = 0; k < kKindNames.size(); ++k) std::cout << std::format("{:8} {}\n", kKindNames[k], counts[k]);
    std::cout << std::format("int sum {}, float sum {:.3f}, string chars {}\n", int_sum, float_sum, string_chars);
    std::vector<std::pair<std::string, long long>> sorted_ops(operators.begin(), operators.end());
    std::sort(sorted_ops.begin(), sorted_ops.end());
    for (const auto& [op, count] : sorted_ops) std::cout << std::format("op {:3} {}\n", op, count);
    return 0;
}
