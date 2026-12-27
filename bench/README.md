# Benchmarks

[RESULTS.md](RESULTS.md) has the results, won and lost, and how they were measured. The programs:

| Folder | Content |
|---|---|
| `suite/` | 22 ordinary programs, each in Cypra, in C++ twice (as most people write it, and by an expert) and in Rust. `python bench/suite/build.py --runs 5` builds all versions, checks that they print the same and shows their times |
| `src/` | seven small programs in Cypra, C, Rust, Go, Java, JavaScript and Python |
| `python/` | programs that are the same text for Cypra and for Python: `cypra run bench/python/fft.py`, `python bench/python/fft.py`. `numba/` has the ten programs of the README for Numba with as few changes as it needs, `numba_fast/` rewritten for speed |
| `gpu/` | loops of numbers on the processor and on the graphics card, against C++ with OpenMP; `gpu/cuda/` against CUDA C++ (`python3 run.py`, on a computer with an NVIDIA card and `nvcc`) |
| `goose/` | our versions of the 16 benchmark programs of the [Goose language](https://github.com/aardappel/goose); `NAME.cyp` as one writes it, `NAME_tuned.cyp` with the methods of its expert versions. The rivals' programs are in the folder `bench` of that project |
| `collections/` | our versions of the programs of [Programming-Language-Benchmarks](https://github.com/hanabi1224/Programming-Language-Benchmarks), [LangArena](https://github.com/kostya/LangArena), [plb2](https://github.com/attractivechaos/plb2) and [kostya/benchmarks](https://github.com/kostya/benchmarks). The rivals' programs and the inputs are in those projects |
| `arena/` | the complete LangArena program with its fifty benchmarks: `cypra build main.cyp`, then `./main run.js`. [ARENA.md](ARENA.md) has the results against Goose, C++ and Rust |
| `variants.cyp` | small changes to a CRC and to a matrix product, to see which of them the compiler still recognizes; the file says how to switch that off |

You need GCC and, for the rivals, `rustc`. Results on another machine will differ; we are glad to hear about rows where Cypra is slow.
