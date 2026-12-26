// words: how often each word of a large text occurs (ordinary modern C++).
// The text is shakespeare.txt repeated REPEAT times. It is lower-cased and split at whitespace; the program counts every
// word and prints the number of distinct words, the number of words and the 20 most frequent words (equal counts in
// alphabetical order).
#include <algorithm>
#include <cctype>
#include <format>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

constexpr int REPEAT = 60;

std::string read_file(const std::string& path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) throw std::runtime_error("cannot open " + path);
    std::stringstream buffer;
    buffer << in.rdbuf();
    return buffer.str();
}

int main() {
    const std::string piece = read_file("shakespeare.txt");
    std::string text;
    for (int i = 0; i < REPEAT; ++i) text += piece;
    std::transform(text.begin(), text.end(), text.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });

    std::unordered_map<std::string, long long> counts;
    const size_t n = text.size();
    size_t i = 0;
    while (i < n) {
        while (i < n && std::isspace(static_cast<unsigned char>(text[i]))) ++i;
        const size_t start = i;
        while (i < n && !std::isspace(static_cast<unsigned char>(text[i]))) ++i;
        if (i > start) ++counts[text.substr(start, i - start)];
    }

    long long total = 0;
    for (const auto& [word, count] : counts) total += count;
    std::vector<std::pair<std::string, long long>> items(counts.begin(), counts.end());
    std::sort(items.begin(), items.end(), [](const auto& a, const auto& b) {
        if (a.second != b.second) return a.second > b.second;
        return a.first < b.first;
    });
    std::cout << std::format("{} distinct words, {} words\n", counts.size(), total);
    for (size_t k = 0; k < 20 && k < items.size(); ++k) std::cout << std::format("{:8} {}\n", items[k].second, items[k].first);
    return 0;
}
