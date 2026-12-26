// Counts the k-mers of a random DNA string in a hash map and prints the most frequent ones, for several k (like the k-nucleotide program).
#include <algorithm>
#include <cstdint>
#include <iostream>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

// The minimal standard generator of Park and Miller: every version of this program draws the same numbers.
class Random {
public:
    explicit Random(std::uint64_t seed) : state_(seed) {}
    std::uint64_t next() {
        state_ = state_ * 48271 % 2147483647;
        return state_;
    }

private:
    std::uint64_t state_;
};

std::string make_dna(int length, Random& rng) {
    const std::string bases = "AAACCGGTTT";  // A and T are more frequent than C and G
    std::string dna;
    dna.reserve(length);
    for (int i = 0; i < length; ++i) dna += bases[rng.next() % 10];
    return dna;
}

std::unordered_map<std::string, int> count_kmers(const std::string& dna, int k) {
    std::unordered_map<std::string, int> counts;
    for (size_t i = 0; i + k <= dna.size(); ++i) ++counts[dna.substr(i, k)];
    return counts;
}

int main() {
    Random rng(7);
    const std::string dna = make_dna(1'500'000, rng);
    for (int k : {1, 2, 3, 4, 6, 8, 10}) {
        const auto counts = count_kmers(dna, k);
        std::vector<std::pair<std::string, int>> items(counts.begin(), counts.end());
        std::sort(items.begin(), items.end(), [](const auto& a, const auto& b) {
            return a.second != b.second ? a.second > b.second : a.first < b.first;
        });
        std::cout << "k=" << k << ": " << counts.size() << " distinct,";
        for (size_t i = 0; i < items.size() && i < 5; ++i) std::cout << ' ' << items[i].first << '=' << items[i].second;
        std::cout << '\n';
    }
}
