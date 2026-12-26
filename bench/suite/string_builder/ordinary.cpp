// string_builder, ordinary C++: lines made with std::format into a std::vector<std::string> and joined, then split into
// std::string_view pieces and parsed with std::from_chars, counted in std::unordered_map / std::map.
#include <algorithm>
#include <array>
#include <cctype>
#include <charconv>
#include <cstdint>
#include <format>
#include <iostream>
#include <map>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

const std::array<std::string, 16> FIRST = {"Ali",   "Sara",   "Omar",   "Noor",   "Zaid",  "Huda",   "Karim",   "Layla",
                                           "Yusuf", "Mariam", "Hassan", "Fatima", "Ahmed", "Zainab", "Mustafa", "Rana"};
const std::array<std::string, 12> LAST = {"Haddad", "Najjar", "Khalil",  "Saleh",   "Mansour", "Jaber",
                                          "Aziz",   "Rahman", "Obeidi", "Jubouri", "Tamimi",  "Dulaimi"};
const std::array<std::string, 16> CITIES = {"Baghdad",   "Basra",  "Mosul",  "Erbil",    "Najaf",  "Karbala", "Kirkuk", "Sulaymaniyah",
                                            "Nasiriyah", "Amarah", "Ramadi", "Fallujah", "Hillah", "Kut",     "Duhok",  "Samarra"};
const std::array<std::string, 8> TAGS = {"new", "vip", "late", "gift", "cash", "card", "online", "local"};

// Park and Miller's minimal standard generator: the same numbers in every language.
class Random {
public:
    explicit Random(std::int64_t seed) : state_(seed) {}
    std::int64_t below(std::int64_t n) {
        state_ = state_ * 48271 % 2147483647;
        return state_ % n;
    }

private:
    std::int64_t state_;
};

std::string join(const std::vector<std::string>& parts, std::string_view sep) {
    std::size_t size = 0;
    for (const auto& p : parts) size += p.size() + sep.size();
    std::string out;
    out.reserve(size);
    for (std::size_t i = 0; i < parts.size(); ++i) {
        if (i > 0) out += sep;
        out += parts[i];
    }
    return out;
}

std::vector<std::string_view> split(std::string_view text, char sep) {
    std::vector<std::string_view> parts;
    std::size_t start = 0;
    while (true) {
        const std::size_t end = text.find(sep, start);
        if (end == std::string_view::npos) {
            parts.push_back(text.substr(start));
            return parts;
        }
        parts.push_back(text.substr(start, end - start));
        start = end + 1;
    }
}

std::vector<std::string_view> split_whitespace(std::string_view text) {
    std::vector<std::string_view> words;
    std::size_t i = 0;
    while (i < text.size()) {
        while (i < text.size() && std::isspace(static_cast<unsigned char>(text[i]))) ++i;
        const std::size_t start = i;
        while (i < text.size() && !std::isspace(static_cast<unsigned char>(text[i]))) ++i;
        if (i > start) words.push_back(text.substr(start, i - start));
    }
    return words;
}

std::size_t count(std::string_view text, std::string_view what) {
    std::size_t n = 0;
    for (std::size_t at = text.find(what); at != std::string_view::npos; at = text.find(what, at + what.size())) ++n;
    return n;
}

template <typename T>
T parse(std::string_view s) {
    T value{};
    std::from_chars(s.data(), s.data() + s.size(), value);
    return value;
}

std::string make_text(int n, std::int64_t seed) {
    Random rng(seed);
    std::vector<std::string> rows;
    rows.reserve(n);
    for (int i = 0; i < n; ++i) {
        const std::string& first = FIRST[rng.below(FIRST.size())];
        const std::string& last = LAST[rng.below(LAST.size())];
        const std::string& city = CITIES[rng.below(CITIES.size())];
        const int age = 18 + static_cast<int>(rng.below(60));
        const std::int64_t cents = rng.below(10000000);
        const int count = 1 + static_cast<int>(rng.below(3));
        std::vector<std::string> picked;
        for (int k = 0; k < count; ++k) picked.push_back(TAGS[rng.below(TAGS.size())]);
        rows.push_back(std::format("{:07d};{} {};{};{};{:.2f};{}", i, first, last, city, age, cents / 100.0, join(picked, " ")));
    }
    return join(rows, "\n");
}

int main() {
    const std::string text = make_text(800000, 11);
    const std::vector<std::string_view> lines = split(text, '\n');
    const auto newlines = std::count(text.begin(), text.end(), '\n');
    std::cout << std::format("characters={} lines={} newlines={}\n", text.size(), lines.size(), newlines);

    double total = 0.0;
    std::int64_t ages = 0, number_sum = 0;
    std::unordered_map<std::string, int> per_city, per_tag;
    std::string longest;
    for (std::string_view line : lines) {
        const std::vector<std::string_view> fields = split(line, ';');
        total += parse<double>(fields[4]);
        ages += parse<int>(fields[3]);
        per_city[std::string(fields[2])] += 1;
        for (std::string_view tag : split(fields[5], ' ')) per_tag[std::string(tag)] += 1;
        if (fields[1].size() > longest.size()) longest = fields[1];
        number_sum += parse<int>(fields[0]);
    }
    std::cout << std::format("total={:.2f} mean_age={:.4f} longest={} number_sum={}\n", total,
                             static_cast<double>(ages) / lines.size(), longest, number_sum);

    const std::vector<std::string_view> words = split_whitespace(text);
    std::string initials;
    for (std::string_view w : words) initials += w[0];
    const auto digits = std::count_if(initials.begin(), initials.end(), [](unsigned char c) { return std::isdigit(c); });
    std::cout << std::format("words={} initials={} A={} digits={}\n", words.size(), initials.size(),
                             std::count(initials.begin(), initials.end(), 'A'), digits);

    std::string csv = text;
    std::replace(csv.begin(), csv.end(), ';', ',');
    std::string upper = csv;
    std::transform(upper.begin(), upper.end(), upper.begin(), [](unsigned char c) { return std::toupper(c); });
    std::cout << std::format("commas={} BAGHDAD={} VIP={}\n", std::count(csv.begin(), csv.end(), ','), count(upper, "BAGHDAD"),
                             count(upper, "VIP"));

    const std::map<std::string, int> cities(per_city.begin(), per_city.end());
    for (const auto& [city, n] : cities) std::cout << std::format("{:<14}{:>8}\n", city, n);
    const std::map<std::string, int> tags(per_tag.begin(), per_tag.end());
    std::string tag_line;
    for (const auto& [tag, n] : tags) tag_line += std::format("{}{}={}", tag_line.empty() ? "" : ", ", tag, n);
    std::cout << tag_line << "\n";
}
