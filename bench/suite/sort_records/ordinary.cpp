// Sorts a million employee records by two keys (department, then salary from high to low; then name, then id),
// and three million floats by value.
#include <algorithm>
#include <cstdint>
#include <format>
#include <iostream>
#include <string>
#include <tuple>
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

struct Employee {
    int id;
    std::string name;
    int department;
    double salary;
};

long long checksum(const std::vector<Employee>& staff) {
    long long h = 0;
    for (const Employee& e : staff) h = (h * 31 + e.id) % 1'000'000'007;
    return h;
}

int main() {
    Random rng(42);
    std::vector<Employee> staff;
    staff.reserve(1'000'000);
    for (int i = 0; i < 1'000'000; ++i) {
        std::string name = std::format("emp{:06}", rng.next() % 1'000'000);
        int department = static_cast<int>(rng.next() % 100);
        double salary = rng.next() / 2147483647.0 * 100'000;
        staff.push_back({i, std::move(name), department, salary});
    }

    std::sort(staff.begin(), staff.end(), [](const Employee& a, const Employee& b) {
        return std::tie(a.department, b.salary) < std::tie(b.department, a.salary);
    });
    const Employee* first = &staff.front();
    const Employee* last = &staff.back();
    std::cout << std::format("by department: checksum {}, first {} {} {:.4f}, last {} {} {:.4f}\n", checksum(staff), first->id,
                             first->department, first->salary, last->id, last->department, last->salary);

    std::sort(staff.begin(), staff.end(), [](const Employee& a, const Employee& b) { return std::tie(a.name, a.id) < std::tie(b.name, b.id); });
    first = &staff.front();
    last = &staff.back();
    std::cout << std::format("by name: checksum {}, first {} {}, last {} {}\n", checksum(staff), first->id, first->name, last->id, last->name);

    std::vector<double> values;
    values.reserve(3'000'000);
    for (int i = 0; i < 3'000'000; ++i) values.push_back(rng.next() / 2147483647.0);
    std::sort(values.begin(), values.end());
    const size_t n = values.size();
    std::cout << std::format("floats: {:.9f} {:.9f} {:.9f} {:.9f} {:.9f}\n", values[0], values[n / 4], values[n / 2], values[3 * n / 4], values[n - 1]);
}
