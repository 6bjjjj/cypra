// dict_of_lists, optimized C++: the same records, the same three dicts of lists and the same output, tuned without limits.
//  * A record is 7 bytes in five flat arrays (structure of arrays). Its names are numbers into the name tables, as the Cypra
//    record holds references to the shared strings, so a dict keyed by a name is an array indexed by that number (a perfect
//    hash: the keys are the 50000 customers, 16 cities and 16 x 16 pairs).
//  * The dicts of lists are built as in the program, every record appended to the list of its key in record order, but laid out
//    flat: a first pass counts the length of every list, a second writes each element straight into its place (one block of
//    memory per dict, no growing). The lists of by_customer hold the records (by their index, as Python lists hold references),
//    by_city the amounts and by_pair the quantities.
//  * Every aggregate is then taken from these lists: the totals of the customers, the product and city sets (bit masks), the
//    favourite products of the best five, the sizes, the totals, means and maxima of the cities, and their medians from a sorted
//    copy of each list (a radix sort of the 16-bit amounts: the same element as sorted(amounts)[len // 2]).
//  * sorted(...) sorts everything (std::sort, the same order) and keeps the first entries.
//  * The generator is Park and Miller's with the modulo 2^31 - 1 done by a shift and an addition.
#include <algorithm>
#include <bit>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <numeric>

constexpr int N = 3000000, CUSTOMERS = 50000, NCITY = 16, NPROD = 16, NPAIR = NCITY * NPROD;
static const char* const CITIES[NCITY] = {"Baghdad", "Basra",  "Mosul",  "Erbil",    "Najaf",  "Karbala", "Kirkuk", "Sulaymaniyah",
                                          "Nasiriyah", "Amarah", "Ramadi", "Fallujah", "Hillah", "Kut", "Duhok", "Samarra"};
static const char* const PRODUCTS[NPROD] = {"tea", "rice",    "dates",    "bread",  "lamb",   "chicken", "sugar",  "flour",
                                            "oil", "beans", "lentils", "tomatoes", "onions", "yogurt", "cheese", "honey"};

struct Random {
    std::uint64_t state;
    inline std::uint32_t below(std::uint32_t n) {
        const std::uint64_t x = state * 48271;                       // < 2^47
        std::uint64_t r = (x & 0x7fffffffULL) + (x >> 31);           // 2^31 = 1 (mod 2^31 - 1)
        r -= r >= 0x7fffffffULL ? 0x7fffffffULL : 0;
        state = r;
        return static_cast<std::uint32_t>(r % n);
    }
};

// the records
alignas(64) static std::uint16_t customer_of[N], cents_of[N];
alignas(64) static std::uint8_t city_of[N], product_of[N], quantity_of[N];
static char names[CUSTOMERS][16];

// the dicts of lists: the list of key k is items[start[k] .. start[k + 1])
alignas(64) static std::uint32_t customer_start[CUSTOMERS + 1], customer_items[N];   // records
alignas(64) static std::uint32_t city_start[NCITY + 1], city_items[N];               // amounts
alignas(64) static std::uint32_t pair_start[NPAIR + 1];
alignas(64) static std::uint8_t pair_items[N];                                        // quantities
alignas(64) static std::uint32_t sorted_amounts[N], radix_tmp[N];

alignas(64) static std::int64_t spent[CUSTOMERS];
alignas(64) static std::uint32_t sizes[CUSTOMERS];

// one list of amounts (< 2^16) sorted into out: two passes of a radix sort by bytes, stable, from the low byte up
static void sort_amounts(const std::uint32_t* in, std::uint32_t n, std::uint32_t* out) {
    std::uint32_t low[257] = {}, high[257] = {};
    for (std::uint32_t i = 0; i < n; ++i) { low[(in[i] & 0xff) + 1]++; high[(in[i] >> 8) + 1]++; }
    for (int b = 0; b < 256; ++b) { low[b + 1] += low[b]; high[b + 1] += high[b]; }
    for (std::uint32_t i = 0; i < n; ++i) radix_tmp[low[in[i] & 0xff]++] = in[i];
    for (std::uint32_t i = 0; i < n; ++i) out[high[radix_tmp[i] >> 8]++] = radix_tmp[i];
}

int main() {
    Random rng{7};
    for (int i = 0; i < CUSTOMERS; ++i) std::snprintf(names[i], sizeof names[i], "customer%05d", i);
    for (int i = 0; i < N; ++i) {
        customer_of[i] = static_cast<std::uint16_t>(rng.below(CUSTOMERS));
        city_of[i] = static_cast<std::uint8_t>(rng.below(NCITY));
        product_of[i] = static_cast<std::uint8_t>(rng.below(NPROD));
        quantity_of[i] = static_cast<std::uint8_t>(1 + rng.below(12));
        cents_of[i] = static_cast<std::uint16_t>(25 + rng.below(4000));
    }

    // by_customer[sale.customer].append(sale); by_city[sale.city].append(quantity * cents); by_pair[(city, product)].append(quantity)
    for (int i = 0; i < N; ++i) {
        customer_start[customer_of[i] + 1]++;
        city_start[city_of[i] + 1]++;
        pair_start[city_of[i] * NPROD + product_of[i] + 1]++;
    }
    for (int k = 0; k < CUSTOMERS; ++k) customer_start[k + 1] += customer_start[k];
    for (int k = 0; k < NCITY; ++k) city_start[k + 1] += city_start[k];
    for (int k = 0; k < NPAIR; ++k) pair_start[k + 1] += pair_start[k];
    {
        static std::uint32_t customer_end[CUSTOMERS];
        std::uint32_t city_end[NCITY], pair_end[NPAIR];
        std::memcpy(customer_end, customer_start, sizeof customer_end);
        std::memcpy(city_end, city_start, sizeof city_end);
        std::memcpy(pair_end, pair_start, sizeof pair_end);
        for (int i = 0; i < N; ++i) customer_items[customer_end[customer_of[i]]++] = static_cast<std::uint32_t>(i);
        for (int i = 0; i < N; ++i) city_items[city_end[city_of[i]]++] = static_cast<std::uint32_t>(quantity_of[i]) * cents_of[i];
        for (int i = 0; i < N; ++i) pair_items[pair_end[city_of[i] * NPROD + product_of[i]]++] = quantity_of[i];
    }

    // spent = {name: sum(s.quantity * s.cents for s in group) ...}
    for (int c = 0; c < CUSTOMERS; ++c) {
        std::int64_t total = 0;
        for (std::uint32_t j = customer_start[c]; j < customer_start[c + 1]; ++j) {
            const std::uint32_t s = customer_items[j];
            total += static_cast<std::uint32_t>(quantity_of[s]) * cents_of[s];
        }
        spent[c] = total;
    }
    // ranking = sorted(spent.items(), key=lambda item: (-item[1], item[0])) over the customers that have a group
    static std::uint16_t ranking[CUSTOMERS];
    int present = 0;
    for (int c = 0; c < CUSTOMERS; ++c)
        if (customer_start[c + 1] > customer_start[c]) ranking[present++] = static_cast<std::uint16_t>(c);
    std::sort(ranking, ranking + present, [](std::uint16_t a, std::uint16_t b) {
        return spent[a] != spent[b] ? spent[a] > spent[b] : std::strcmp(names[a], names[b]) < 0;
    });
    for (int k = 0; k < 5 && k < present; ++k) {
        const unsigned c = ranking[k];
        std::int64_t bought[NPROD] = {};
        unsigned cities = 0;
        for (std::uint32_t j = customer_start[c]; j < customer_start[c + 1]; ++j) {
            const std::uint32_t s = customer_items[j];
            bought[product_of[s]] += quantity_of[s];
            cities |= 1u << city_of[s];
        }
        // min(bought.items(), key=lambda item: (-item[1], item[0])) over the products that were bought
        int favourite = -1;
        for (int p = 0; p < NPROD; ++p) {
            if (bought[p] == 0) continue;
            if (favourite < 0 || bought[p] > bought[favourite] ||
                (bought[p] == bought[favourite] && std::strcmp(PRODUCTS[p], PRODUCTS[favourite]) < 0))
                favourite = p;
        }
        std::printf("%s: %u purchases, %.2f spent, %d cities, favourite %s\n", names[c], customer_start[c + 1] - customer_start[c],
                    spent[c] / 100.0, std::popcount(cities), PRODUCTS[favourite]);
    }
    // sizes = [len(group) ...]; complete = groups whose product set has all 16 products
    int n_sizes = 0, complete = 0;
    for (int c = 0; c < CUSTOMERS; ++c)
        if (customer_start[c + 1] > customer_start[c]) sizes[n_sizes++] = customer_start[c + 1] - customer_start[c];
    for (int c = 0; c < CUSTOMERS; ++c) {
        if (customer_start[c + 1] == customer_start[c]) continue;
        unsigned products = 0;
        for (std::uint32_t j = customer_start[c]; j < customer_start[c + 1]; ++j) products |= 1u << product_of[customer_items[j]];
        complete += std::popcount(products) == NPROD;
    }
    std::printf("customers=%d smallest=%u largest=%u bought_everything=%d\n", present, *std::min_element(sizes, sizes + n_sizes),
                *std::max_element(sizes, sizes + n_sizes), complete);

    int by_name[NCITY];
    std::iota(by_name, by_name + NCITY, 0);
    std::sort(by_name, by_name + NCITY, [](int a, int b) { return std::strcmp(CITIES[a], CITIES[b]) < 0; });
    for (int t : by_name) {
        const std::uint32_t* amounts = city_items + city_start[t];
        const std::uint32_t n = city_start[t + 1] - city_start[t];
        std::int64_t total = 0;
        std::uint32_t most = 0;
        for (std::uint32_t i = 0; i < n; ++i) total += amounts[i];
        for (std::uint32_t i = 0; i < n; ++i) most = std::max(most, amounts[i]);
        sort_amounts(amounts, n, sorted_amounts);
        const std::uint32_t median = sorted_amounts[n / 2];
        std::printf("%-13s%8u%14.2f%9.2f%9.2f%9.2f\n", CITIES[t], n, total / 100.0, static_cast<double>(total) / n / 100.0,
                    median / 100.0, most / 100.0);
    }

    struct PairTotal { int city, product; std::int64_t quantity; };
    PairTotal totals[NPAIR];
    int n_pairs = 0;
    for (int k = 0; k < NPAIR; ++k) {
        if (pair_start[k + 1] == pair_start[k]) continue;
        std::int64_t q = 0;
        for (std::uint32_t j = pair_start[k]; j < pair_start[k + 1]; ++j) q += pair_items[j];
        totals[n_pairs++] = {k / NPROD, k % NPROD, q};
    }
    auto by_names = [](const PairTotal& a, const PairTotal& b) {
        const int c = std::strcmp(CITIES[a.city], CITIES[b.city]);
        return c != 0 ? c < 0 : std::strcmp(PRODUCTS[a.product], PRODUCTS[b.product]) < 0;
    };
    PairTotal best[NPAIR], worst[NPAIR];
    std::copy(totals, totals + n_pairs, best);
    std::copy(totals, totals + n_pairs, worst);
    std::sort(best, best + n_pairs, [&](const PairTotal& a, const PairTotal& b) {
        return a.quantity != b.quantity ? a.quantity > b.quantity : by_names(a, b);
    });
    std::sort(worst, worst + n_pairs, [&](const PairTotal& a, const PairTotal& b) {
        return a.quantity != b.quantity ? a.quantity < b.quantity : by_names(a, b);
    });
    std::printf("best: %s/%s=%lld, %s/%s=%lld, %s/%s=%lld\n", CITIES[best[0].city], PRODUCTS[best[0].product], (long long)best[0].quantity,
                CITIES[best[1].city], PRODUCTS[best[1].product], (long long)best[1].quantity, CITIES[best[2].city],
                PRODUCTS[best[2].product], (long long)best[2].quantity);
    std::printf("worst: %s/%s=%lld, %s/%s=%lld, %s/%s=%lld\n", CITIES[worst[0].city], PRODUCTS[worst[0].product],
                (long long)worst[0].quantity, CITIES[worst[1].city], PRODUCTS[worst[1].product], (long long)worst[1].quantity,
                CITIES[worst[2].city], PRODUCTS[worst[2].product], (long long)worst[2].quantity);
}
