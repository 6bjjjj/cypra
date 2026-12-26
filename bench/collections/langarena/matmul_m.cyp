# Matmul::T4, T8, T16: the same product, its rows in 4, 8 or 16 parts that are worked on at the same time
from bench import Benchmark, config_i64, run_benchmarks
from helper import checksum_f64
from matmul import Matrix, dot, matgen, transpose

def some_rows(a: Matrix, columns: Matrix, first: int, last: int) -> Matrix:
    return [[dot(a[i], column) for column in columns] for i in range(first, last)]

def matmul(a: Matrix, b: Matrix, parts: int) -> Matrix:
    columns, n = transpose(b), len(a)
    return [row for part in parallel [some_rows(a, columns, n * k // parts, n * (k + 1) // parts) for k in range(parts)] for row in part]

class Threads(Benchmark):
    parts: int = 1
    a: Matrix = []
    b: Matrix = []
    def prepare(self):
        n = config_i64(self.name, "n")
        self.a = matgen(n)
        self.b = matgen(n)
    def run(self, iteration: int):
        c = matmul(self.a, self.b, self.parts)
        middle = len(c) // 2
        self.result = self.result +% checksum_f64(c[middle][middle])

def benchmarks() -> dict[str, Benchmark]: return {"Matmul::T4": Threads(parts=4), "Matmul::T8": Threads(parts=8), "Matmul::T16": Threads(parts=16)}
if __name__ == "__main__": run_benchmarks(benchmarks())
