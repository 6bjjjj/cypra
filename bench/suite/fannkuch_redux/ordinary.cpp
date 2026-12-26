// Fannkuch-redux: for every permutation of 0..n-1, count how often the front has to be reversed until 0 is in front.
#include <algorithm>
#include <cstdio>
#include <numeric>
#include <utility>
#include <vector>

namespace {

constexpr int kN = 10;

// Returns {checksum, maximum number of flips}.
std::pair<int, int> fannkuch(int n) {
    std::vector<int> perm1(n), perm(n), count(n);
    std::iota(perm1.begin(), perm1.end(), 0);
    int max_flips = 0;
    int checksum = 0;
    int perm_count = 0;
    int r = n;
    while (true) {
        for (; r != 1; --r) {
            count[r - 1] = r;
        }
        perm = perm1;
        int flips = 0;
        for (int k = perm[0]; k != 0; k = perm[0]) {
            std::reverse(perm.begin(), perm.begin() + k + 1);
            ++flips;
        }
        max_flips = std::max(max_flips, flips);
        checksum += perm_count % 2 == 0 ? flips : -flips;
        // next permutation: rotate the first r + 1 elements until count[r] runs out
        while (true) {
            if (r == n) {
                return {checksum, max_flips};
            }
            std::rotate(perm1.begin(), perm1.begin() + 1, perm1.begin() + r + 1);
            if (--count[r] > 0) {
                break;
            }
            ++r;
        }
        ++perm_count;
    }
}

}  // namespace

int main() {
    const auto [checksum, max_flips] = fannkuch(kN);
    std::printf("%d\nPfannkuchen(%d) = %d\n", checksum, kN, max_flips);
}
