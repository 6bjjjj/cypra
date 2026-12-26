# The harness of LangArena (github.com/kostya/LangArena): reads run.js or test.js, runs the benchmarks in the order of that file, and prints time
# and checksum of each like the programs of the other languages.
#
# A benchmark is a class derived from Benchmark, without constructor arguments, and every file of benchmarks is a program of its own
# (`cypra run sieve.cyp test.js`), which arena.py uses to build and compare one file quickly:
#
#     from bench import Benchmark, config_i64, run_benchmarks
#     class Sieve(Benchmark):
#         limit: int = 0                                                    # declared with a default: a field that only prepare() creates is
#         def prepare(self): self.limit = config_i64(self.name, "limit")    # checked at every use. prepare() is not timed.
#         def run(self, iteration: int): self.result = self.result +% ...   # timed: `iterations` calls, after some more to warm up
#         # checksum() returns self.result, unless the class has a checksum() of its own
#     def benchmarks() -> dict[str, Benchmark]: return {"Etc::Sieve": Sieve()}
#     if __name__ == "__main__": run_benchmarks(benchmarks())
#
# main.cyp joins the tables of all files.
import json, os, sys, time
from helper import reset

extern "time.h" def clock() -> int                    # processor time of this program in microseconds

class Benchmark:
    name: str = ""                                    # as in run.js; set before prepare()
    result: u32 = 0
    def prepare(self): pass
    def run(self, iteration: int): raise NotImplementedError("run")
    def warmup(self, iterations: int):
        for i in range(iterations): self.run(i)
    def checksum(self) -> u32: return self.result

# --- the configuration: a JSON list of objects, one for each benchmark, read when it is needed first
order: list[str] = []
config: dict[str, json.Value] = {}

def load_config():
    with open(sys.argv[1] if len(sys.argv) > 1 else "../run.js") as f:
        for entry in json.load(f):
            name = entry["name"].as_str()
            order.append(name)
            config[name] = entry

def config_entry(name: str) -> json.Value:
    if not config: load_config()
    return config[name]

def config_i64(name: str, field: str) -> int: return config_entry(name)[field].as_int()
def config_s(name: str, field: str) -> str: return config_entry(name)[field].as_str()

# --- the loop over the benchmarks
def run_benchmarks(table: dict[str, Benchmark], complete: bool = False):
    """program [run.js [part of a name]]     complete: `table` should contain everything that the file lists"""
    wanted = sys.argv[2].lower() if len(sys.argv) > 2 else ""
    print("start:", time.time_ns() // 1_000_000)
    if not config: load_config()
    total, ok, fails = 0.0, 0, 0
    for name in order:
        if wanted not in name.lower(): continue
        if name not in table:
            if complete: print(f"Warning: Benchmark '{name}' defined in config but not found in code")
            continue
        b = table.pop(name)                           # its memory is free again after its run
        b.name = name
        n = config_i64(name, "iterations")
        reset()
        b.prepare()
        b.warmup(config_i64(name, "warmup_iterations") if "warmup_iterations" in config_entry(name) else max(int(n * 0.2), 1))
        reset()
        print(f"{name}: ", end="", flush=True)
        start, cpu = time.perf_counter(), clock()
        for i in range(n): b.run(i)
        seconds, cpu = time.perf_counter() - start, clock() - cpu
        actual, expected = b.checksum(), u32(config_i64(name, "checksum"))
        if actual == expected: ok += 1
        else: fails += 1
        print("OK" if actual == expected else f"ERR[actual={actual}, expected={expected}]", f"in {seconds:.3f}s", flush=True)
        if "ARENA_CPU" in os.environ: eprint(f"cpu {cpu / 1e6:.6f} {seconds:.6f}")      # for arena.py
        total += seconds
    if ok + fails > 0: print(f"Summary: {total:.4f}s, {ok + fails}, {ok}, {fails}")
    if fails > 0: exit(1)
