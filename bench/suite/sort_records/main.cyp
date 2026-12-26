# Sorts a million employee records by two keys (department, then salary from high to low; then name, then id),
# and three million floats by value.
from dataclasses import dataclass


class Random:
    """The minimal standard generator of Park and Miller: every version of this program draws the same numbers."""

    def __init__(self, seed):
        self.state = seed

    def next(self):
        self.state = self.state * 48271 % 2147483647
        return self.state


@dataclass
class Employee:
    id: int
    name: str
    department: int
    salary: float


def checksum(staff):
    h = 0
    for e in staff:
        h = (h * 31 + e.id) % 1_000_000_007
    return h


def main():
    rng = Random(42)
    staff = []
    for i in range(1_000_000):
        name = f"emp{rng.next() % 1_000_000:06d}"
        department = rng.next() % 100
        salary = rng.next() / 2147483647 * 100_000
        staff.append(Employee(i, name, department, salary))

    staff.sort(key=lambda e: (e.department, -e.salary))
    first, last = staff[0], staff[-1]
    print(f"by department: checksum {checksum(staff)}, first {first.id} {first.department} {first.salary:.4f}, "
          f"last {last.id} {last.department} {last.salary:.4f}")

    staff.sort(key=lambda e: (e.name, e.id))
    first, last = staff[0], staff[-1]
    print(f"by name: checksum {checksum(staff)}, first {first.id} {first.name}, last {last.id} {last.name}")

    values = [rng.next() / 2147483647 for _ in range(3_000_000)]
    values.sort()
    n = len(values)
    print(f"floats: {values[0]:.9f} {values[n // 4]:.9f} {values[n // 2]:.9f} {values[3 * n // 4]:.9f} {values[-1]:.9f}")
