// dict_of_lists, ordinary C++: records in a std::vector, groups in std::unordered_map<key, std::vector<...>>,
// aggregation with std::accumulate, std::sort and std::unordered_set, as it is usually written at work.
#include <algorithm>
#include <array>
#include <cstdint>
#include <format>
#include <functional>
#include <iostream>
#include <numeric>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

const std::array<std::string, 16> CITIES = {"Baghdad", "Basra",  "Mosul",    "Erbil",  "Najaf",   "Karbala", "Kirkuk", "Sulaymaniyah",
                                            "Nasiriyah", "Amarah", "Ramadi", "Fallujah", "Hillah", "Kut", "Duhok", "Samarra"};
const std::array<std::string, 16> PRODUCTS = {"tea", "rice",    "dates",    "bread",  "lamb",   "chicken", "sugar",  "flour",
                                              "oil", "beans", "lentils", "tomatoes", "onions", "yogurt", "cheese", "honey"};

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

struct Sale {
    std::string customer;
    std::string city;
    std::string product;
    int quantity;
    int cents;
};

std::vector<Sale> make_sales(int n, std::int64_t seed) {
    Random rng(seed);
    std::vector<std::string> customers;
    for (int i = 0; i < 50000; ++i) customers.push_back(std::format("customer{:05d}", i));
    std::vector<Sale> sales;
    sales.reserve(n);
    for (int i = 0; i < n; ++i) {
        const std::string& customer = customers[rng.below(customers.size())];
        const std::string& city = CITIES[rng.below(CITIES.size())];
        const std::string& product = PRODUCTS[rng.below(PRODUCTS.size())];
        const int quantity = 1 + static_cast<int>(rng.below(12));
        const int cents = 25 + static_cast<int>(rng.below(4000));
        sales.push_back(Sale{customer, city, product, quantity, cents});
    }
    return sales;
}

template <typename T>
T median(std::vector<T> values) {
    std::sort(values.begin(), values.end());
    return values[values.size() / 2];
}

using Pair = std::pair<std::string, std::string>;
struct PairHash {
    std::size_t operator()(const Pair& p) const {
        const std::size_t a = std::hash<std::string>{}(p.first), b = std::hash<std::string>{}(p.second);
        return a ^ (b + 0x9e3779b97f4a7c15ULL + (a << 6) + (a >> 2));
    }
};

int main() {
    const std::vector<Sale> sales = make_sales(3000000, 7);

    std::unordered_map<std::string, std::vector<const Sale*>> by_customer;
    for (const Sale& sale : sales) by_customer[sale.customer].push_back(&sale);

    std::unordered_map<std::string, std::vector<int>> by_city;
    for (const Sale& sale : sales) by_city[sale.city].push_back(sale.quantity * sale.cents);

    std::unordered_map<Pair, std::vector<int>, PairHash> by_pair;
    for (const Sale& sale : sales) by_pair[{sale.city, sale.product}].push_back(sale.quantity);

    std::vector<std::pair<std::string, std::int64_t>> ranking;
    ranking.reserve(by_customer.size());
    for (const auto& [name, group] : by_customer) {
        std::int64_t total = 0;
        for (const Sale* s : group) total += s->quantity * s->cents;
        ranking.emplace_back(name, total);
    }
    std::sort(ranking.begin(), ranking.end(), [](const auto& a, const auto& b) {
        return a.second != b.second ? a.second > b.second : a.first < b.first;
    });
    for (std::size_t i = 0; i < 5 && i < ranking.size(); ++i) {
        const auto& [name, total] = ranking[i];
        const auto& group = by_customer.at(name);
        std::unordered_map<std::string, int> bought;
        for (const Sale* s : group) bought[s->product] += s->quantity;
        const auto favourite = std::min_element(bought.begin(), bought.end(), [](const auto& a, const auto& b) {
            return a.second != b.second ? a.second > b.second : a.first < b.first;
        });
        std::unordered_set<std::string> cities;
        for (const Sale* s : group) cities.insert(s->city);
        std::cout << std::format("{}: {} purchases, {:.2f} spent, {} cities, favourite {}\n", name, group.size(), total / 100.0,
                                 cities.size(), favourite->first);
    }
    std::size_t smallest = SIZE_MAX, largest = 0;
    int complete = 0;
    for (const auto& [name, group] : by_customer) {
        smallest = std::min(smallest, group.size());
        largest = std::max(largest, group.size());
        std::unordered_set<std::string> products;
        for (const Sale* s : group) products.insert(s->product);
        if (products.size() == PRODUCTS.size()) ++complete;
    }
    std::cout << std::format("customers={} smallest={} largest={} bought_everything={}\n", by_customer.size(), smallest, largest,
                             complete);

    std::vector<std::string> city_names;
    for (const auto& [city, amounts] : by_city) city_names.push_back(city);
    std::sort(city_names.begin(), city_names.end());
    for (const std::string& city : city_names) {
        const std::vector<int>& amounts = by_city.at(city);
        const std::int64_t total = std::accumulate(amounts.begin(), amounts.end(), std::int64_t{0});
        const int largest_amount = *std::max_element(amounts.begin(), amounts.end());
        std::cout << std::format("{:<13}{:>8}{:>14.2f}{:>9.2f}{:>9.2f}{:>9.2f}\n", city, amounts.size(), total / 100.0,
                                 static_cast<double>(total) / amounts.size() / 100.0, median(amounts) / 100.0,
                                 largest_amount / 100.0);
    }

    std::vector<std::pair<Pair, std::int64_t>> totals;
    for (const auto& [pair, quantities] : by_pair)
        totals.emplace_back(pair, std::accumulate(quantities.begin(), quantities.end(), std::int64_t{0}));
    std::vector<std::pair<Pair, std::int64_t>> best = totals, worst = totals;
    std::sort(best.begin(), best.end(), [](const auto& a, const auto& b) {
        return a.second != b.second ? a.second > b.second : a.first < b.first;
    });
    std::sort(worst.begin(), worst.end(), [](const auto& a, const auto& b) {
        return a.second != b.second ? a.second < b.second : a.first < b.first;
    });
    auto show = [](const std::vector<std::pair<Pair, std::int64_t>>& list) {
        std::string out;
        for (std::size_t i = 0; i < 3 && i < list.size(); ++i) {
            if (i > 0) out += ", ";
            out += std::format("{}/{}={}", list[i].first.first, list[i].first.second, list[i].second);
        }
        return out;
    };
    std::cout << "best: " << show(best) << "\n";
    std::cout << "worst: " << show(worst) << "\n";
}
