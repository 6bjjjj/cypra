// csv_stats: parses a generated CSV file (input.csv) with a hand-written parser and prints statistics for every column
// (ordinary modern C++).
// Fields may be quoted ("a, b"), with doubled quotes inside ("say ""hi""") and line breaks inside. A column whose
// non-empty values are all numbers gets count, missing, min, max, mean and standard deviation; any other column gets the
// number of distinct values, the most frequent one (equal counts: the smallest), and the shortest, longest and mean length.
#include <algorithm>
#include <charconv>
#include <cmath>
#include <format>
#include <fstream>
#include <iostream>
#include <numeric>
#include <optional>
#include <sstream>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

class CsvError : public std::runtime_error {
public:
    using std::runtime_error::runtime_error;
};

using Row = std::vector<std::string>;

std::vector<Row> parse_csv(const std::string& text) {
    std::vector<Row> rows;
    Row row;
    const size_t n = text.size();
    size_t i = 0;
    while (i < n) {
        std::string field;
        if (text[i] == '"') {
            ++i;
            while (true) {
                size_t j = text.find('"', i);
                if (j == std::string::npos) throw CsvError("unterminated quoted field");
                field.append(text, i, j - i);
                if (j + 1 < n && text[j + 1] == '"') {
                    field += '"';
                    i = j + 2;
                } else {
                    i = j + 1;
                    break;
                }
            }
        } else {
            size_t j = i;
            while (j < n && text[j] != ',' && text[j] != '\n') ++j;
            field = text.substr(i, j - i);
            i = j;
        }
        row.push_back(std::move(field));
        if (i >= n || text[i] == '\n') {
            rows.push_back(std::move(row));
            row.clear();
            ++i;
        } else if (text[i] == ',') {
            ++i;
        } else {
            throw CsvError(std::format("unexpected character after a quoted field at {}", i));
        }
    }
    return rows;
}

std::optional<std::vector<double>> to_numbers(const std::vector<std::string_view>& values) {
    std::vector<double> numbers;
    for (std::string_view v : values) {
        double x = 0;
        auto [end, ec] = std::from_chars(v.data(), v.data() + v.size(), x);
        if (ec != std::errc() || end != v.data() + v.size()) return std::nullopt;
        numbers.push_back(x);
    }
    return numbers;
}

std::string describe(const std::string& name, const std::vector<std::string_view>& column) {
    std::vector<std::string_view> present;
    for (std::string_view v : column)
        if (!v.empty()) present.push_back(v);
    const size_t missing = column.size() - present.size();
    if (auto numbers = to_numbers(present); numbers && !numbers->empty()) {
        const size_t n = numbers->size();
        const double mean = std::accumulate(numbers->begin(), numbers->end(), 0.0) / n;
        double squares = 0.0;
        for (double x : *numbers) squares += x * x;
        const double variance = squares / n - mean * mean;
        const double std_dev = std::sqrt(std::max(variance, 0.0));
        const auto [lo, hi] = std::minmax_element(numbers->begin(), numbers->end());
        return std::format("{}: numeric, count {}, missing {}, min {:.4f}, max {:.4f}, mean {:.4f}, std {:.4f}", name, n,
                           missing, *lo, *hi, mean, std_dev);
    }
    std::unordered_map<std::string_view, long long> counts;
    for (std::string_view v : present) ++counts[v];
    std::string_view top;
    long long top_count = 0;
    for (const auto& [value, count] : counts) {
        if (count > top_count || (count == top_count && value < top)) {
            top = value;
            top_count = count;
        }
    }
    size_t shortest = present.empty() ? 0 : present.front().size(), longest = 0, total = 0;
    for (std::string_view v : present) {
        shortest = std::min(shortest, v.size());
        longest = std::max(longest, v.size());
        total += v.size();
    }
    return std::format("{}: text, count {}, missing {}, distinct {}, top [{}] x {}, length {}..{}, mean length {:.3f}", name,
                       present.size(), missing, counts.size(), top, top_count, shortest, longest,
                       static_cast<double>(total) / present.size());
}

std::string read_file(const std::string& path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) throw std::runtime_error("cannot open " + path);
    std::stringstream buffer;
    buffer << in.rdbuf();
    return buffer.str();
}

int main() {
    const std::string text = read_file("input.csv");
    const std::vector<Row> rows = parse_csv(text);
    const Row& header = rows.front();
    const size_t data_rows = rows.size() - 1;
    for (size_t k = 1; k < rows.size(); ++k)
        if (rows[k].size() != header.size())
            throw CsvError(std::format("row {} has {} fields, the header {}", k, rows[k].size(), header.size()));
    std::cout << std::format("{} rows, {} columns\n", data_rows, header.size());
    for (size_t j = 0; j < header.size(); ++j) {
        std::vector<std::string_view> column;
        for (size_t k = 1; k < rows.size(); ++k) column.push_back(rows[k][j]);
        std::cout << describe(header[j], column) << '\n';
    }
    return 0;
}
