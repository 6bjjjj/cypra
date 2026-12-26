// list_comprehensions, ordinary C++: the same pipeline written the way it is usually written at work,
// with std::vector, std::copy_if / std::count_if / std::accumulate and std::span for the chunks.
#include <algorithm>
#include <cstdint>
#include <format>
#include <iostream>
#include <iterator>
#include <numeric>
#include <span>
#include <string>
#include <vector>

std::vector<int> random_numbers(int n, std::int64_t seed) {
    std::vector<int> numbers;
    numbers.reserve(n);
    for (int i = 0; i < n; ++i) {
        seed = (seed * 1103515245 + 12345) % 2147483648LL;
        numbers.push_back(static_cast<int>((seed >> 8) % 1000000));
    }
    return numbers;
}

template <typename T>
std::string repr(const std::vector<T>& xs, std::size_t limit) {
    std::string out = "[";
    for (std::size_t i = 0; i < xs.size() && i < limit; ++i) {
        if (i > 0) out += ", ";
        out += std::to_string(xs[i]);
    }
    return out + "]";
}

int main() {
    const std::vector<int> values = random_numbers(3000000, 2024);
    for (int step = 0; step < 8; ++step) {
        std::vector<int> shifted;
        shifted.reserve(values.size());
        for (int v : values) shifted.push_back((v * (2 * step + 3) + step) % 1000000);

        std::vector<int> evens, odds;
        std::copy_if(shifted.begin(), shifted.end(), std::back_inserter(evens), [](int v) { return v % 2 == 0; });
        std::copy_if(shifted.begin(), shifted.end(), std::back_inserter(odds), [](int v) { return v % 2 == 1; });

        std::vector<int> halves;
        halves.reserve(evens.size());
        for (int v : evens) halves.push_back(v / 2);

        std::int64_t square_sum = 0;
        for (int v : odds) square_sum += static_cast<std::int64_t>(v) * v;

        std::vector<double> scaled;
        scaled.reserve(shifted.size());
        for (int v : shifted) scaled.push_back(v / 1024.0);

        std::vector<double> big;
        std::copy_if(scaled.begin(), scaled.end(), std::back_inserter(big), [](double x) { return x > 500.0; });
        const double mean = std::accumulate(big.begin(), big.end(), 0.0) / static_cast<double>(big.size());
        const auto above = std::count_if(big.begin(), big.end(), [mean](double x) { return x > mean; });

        std::vector<int> steps;
        steps.reserve(shifted.size() - 1);
        for (std::size_t i = 1; i < shifted.size(); ++i) steps.push_back(shifted[i] - shifted[i - 1]);
        const auto rises = std::count_if(steps.begin(), steps.end(), [](int d) { return d > 0; });
        const int jump = *std::max_element(steps.begin(), steps.end());

        std::vector<std::size_t> hits;
        for (std::size_t i = 0; i < shifted.size(); ++i)
            if (shifted[i] % 99991 == step) hits.push_back(i);

        std::vector<std::span<const int>> rows;
        for (std::size_t i = 0; i < shifted.size(); i += 1000)
            rows.emplace_back(shifted.data() + i, std::min<std::size_t>(1000, shifted.size() - i));
        std::vector<int> peaks;
        peaks.reserve(rows.size());
        for (const auto& row : rows) peaks.push_back(*std::max_element(row.begin(), row.end()));
        std::vector<int> flat;
        for (const auto& row : rows)
            for (int v : row)
                if (v % 3 == 0) flat.push_back(v);

        std::vector<int> small;
        std::copy_if(halves.begin(), halves.end(), std::back_inserter(small), [](int h) { return h < 1000; });

        const std::int64_t peak_sum = std::accumulate(peaks.begin(), peaks.end(), std::int64_t{0});
        const std::int64_t small_sum = std::accumulate(small.begin(), small.end(), std::int64_t{0});
        std::cout << std::format("step {}: evens={} odds={} square_sum={} big={} mean={:.6f} above={}\n", step, evens.size(),
                                 odds.size(), square_sum, big.size(), mean, above);
        std::cout << std::format("  rises={} jump={} hits={} first={} peaks={} flat={} small={} small_sum={}\n", rises, jump,
                                 hits.size(), repr(hits, 3), peak_sum, flat.size(), small.size(), small_sum);
    }
}
