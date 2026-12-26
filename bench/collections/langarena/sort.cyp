# Sort: quicksort and merge sort by hand, and the sort of the language; list[int]
from bench import Benchmark, config_i64, run_benchmarks
from helper import next_int

class SortBenchmark(Benchmark):
    data: list[int] = []
    def prepare(self): self.data = [next_int(1_000_000) for _ in range(config_i64(self.name, "size"))]
    def sort(self, xs: list[int]): raise NotImplementedError("sort")
    def run(self, iteration: int):
        self.result = self.result +% u32(self.data[next_int(len(self.data))])
        xs = self.data.copy()
        self.sort(xs)
        self.result = self.result +% u32(xs[next_int(len(xs))])

def quick_sort(xs: list[int], low: int, high: int):
    if low >= high: return
    pivot = xs[(low + high) // 2]
    i, j = low, high
    while i <= j:
        while xs[i] < pivot: i += 1
        while xs[j] > pivot: j -= 1
        if i <= j:
            xs[i], xs[j] = xs[j], xs[i]
            i += 1
            j -= 1
    quick_sort(xs, low, j)
    quick_sort(xs, i, high)

def merge_sort(xs: list[int], temp: list[int], left: int, right: int):
    if left >= right: return
    middle = (left + right) // 2
    merge_sort(xs, temp, left, middle)
    merge_sort(xs, temp, middle + 1, right)
    merge(xs, temp, left, middle, right)

def merge(xs: list[int], temp: list[int], left: int, middle: int, right: int):
    for k in range(left, right + 1): temp[k] = xs[k]
    i, j, k = left, middle + 1, left
    while i <= middle and j <= right:
        if temp[i] <= temp[j]:
            xs[k] = temp[i]
            i += 1
        else:
            xs[k] = temp[j]
            j += 1
        k += 1
    while i <= middle:
        xs[k] = temp[i]
        i += 1
        k += 1

class Quick(SortBenchmark):
    def sort(self, xs: list[int]): quick_sort(xs, 0, len(xs) - 1)
class Merge(SortBenchmark):
    def sort(self, xs: list[int]): merge_sort(xs, [0] * len(xs), 0, len(xs) - 1)
class Self(SortBenchmark):
    def sort(self, xs: list[int]): xs.sort()

def benchmarks() -> dict[str, Benchmark]: return {"Sort::Quick": Quick(), "Sort::Merge": Merge(), "Sort::Self": Self()}
if __name__ == "__main__": run_benchmarks(benchmarks())
