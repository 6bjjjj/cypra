# Cypra

**Python-like syntax. Native executables. CPU and GPU parallelism.**

Cypra is a compiled, statically typed programming language for people who enjoy writing Python-style code but want more control over performance without managing memory manually.

Write familiar loops, functions and collections. Let the compiler infer types, optimize numerical code and generate C. GCC then builds a standalone executable that does not require a Python interpreter, Cypra or GCC to run.

[Get started](#quick-start) · [Examples](examples/) · [Benchmarks](#benchmarks) · [Documentation](#documentation) · [Download](https://github.com/6bjjjj/cypra/releases)

> **Early release — v0.1.** Cypra is experimental. Try it, benchmark it on your own machine, and help shape the language.

## Why Cypra?

- **Familiar syntax:** functions, comprehensions, f-strings and collections that feel natural to Python developers.
- **Compile-time type checking:** whole-program type inference, with annotations when you want them.
- **Native performance:** C code generation, automatic vectorization and specialized numerical kernels.
- **Automatic memory management:** tracing garbage collection, with stack allocation and early reclamation where the compiler can apply them.
- **Parallel programming:** `parallel for`, tasks and channels, with checks for conflicting accesses.
- **CPU and GPU from the same language:** write ordinary functions instead of maintaining a separate kernel language.
- **A growing standard library:** more than 120 modules, many with familiar Python API names and most written in Cypra itself.

## Quick start

### Install

**Windows (x86-64)** — PowerShell:

```powershell
irm https://raw.githubusercontent.com/6bjjjj/cypra/main/install.ps1 | iex
```

**Linux (x86-64)** — shell:

```sh
curl -fsSL https://raw.githubusercontent.com/6bjjjj/cypra/main/install.sh | sh
```

Prefer to review the scripts first? See [install.ps1](install.ps1) and [install.sh](install.sh), or browse the [release downloads](https://github.com/6bjjjj/cypra/releases).

The installer downloads the latest release, verifies its SHA-256 checksum, configures your user PATH and compiles a first program. No administrator privileges are needed for Cypra itself.

GCC is required to compile programs. If it is missing, the installer asks before attempting to install it using your system's package manager. On Linux, Clang 16 or later can take its place. If VS Code is installed, the script also sets up the [Cypra extension](tools/vscode/README.md), which provides syntax highlighting, diagnostics, hover information, completion, formatting and a run command.

### Write your first program

Save the following as `hello.cyp`:

```python
def greet(name, times=1):
    for i in range(times):
        print(f"{i + 1}. Hello, {name}!")

greet("world")
greet("Zürich", times=2)
```

Run it or build a standalone executable:

```sh
cypra run hello.cyp
cypra build hello.cyp
```

Output:

```text
1. Hello, world!
1. Hello, Zürich!
2. Hello, Zürich!
```

The first run may take a few seconds while the runtime is compiled. Subsequent runs reuse cached builds when the source is unchanged.

## A closer look at the language

Cypra lets you combine inferred types, user-defined structures, optional values and parallel loops in the same program.

```python
struct Vec2:
    x: float
    y: float
    def __add__(self, o: Vec2) -> Vec2: return Vec2(self.x + o.x, self.y + o.y)

def longest(words):
    return max(words, key=len)

def find(names: list[str], who: str) -> int?:
    return next((i for i, n in enumerate(names) if n == who), None)

print(Vec2(1, 2) + Vec2(3, 4))                  # Vec2(x=4.0, y=6.0)
print(longest(["fig", "banana", "kiwi"]))       # banana
print(find(["ali", "sara"], "sara") ?? -1)      # 1

total = 0
parallel for i in range(100_000_000):           # all cores; compiler checks for conflicting accesses
    total += i % 7
print(total)
```
```text
Vec2(x=4.0, y=6.0)
banana
1
299999995
```

Functions without annotations are specialized for the argument types used at their call sites. Type errors are reported before execution:

```python error
def greet(name: str): print("Hello, " + name)
greet(42)
```

```text
program.cyp:2:7: error: expected str for parameter 'name' of greet() but got int
 2 | greet(42)
           ^^
  hint: convert with str(x) or an f-string
```

Numerical loops can use vector instructions selected at runtime for the CPU. Iterations of a loop run side by side when the compiler can prove that they do not depend on one another. Loops over bits, such as CRC checksums, are recognized by what they calculate and not by how they are written, and matrix products by their form; both get specialized kernels.

## Parallel code on the CPU and GPU

What if moving a loop onto a graphics card did not require rewriting it in a separate language?

```python
import gpu

@gpu
def longest_chain(limit: int) -> int:
    best = 0
    parallel for start in range(1, limit):
        n, steps = start, 0
        while n != 1:
            n = n // 2 if n % 2 == 0 else 3 * n + 1
            steps += 1
        best = max(best, steps)
    return best

print(longest_chain(1_000_000))
```
```text
524
```

The `@gpu` decorator tells Cypra to execute eligible `parallel for` loops on the GPU using OpenGL or the CUDA driver on NVIDIA hardware. If no suitable graphics card is available, the function runs in parallel on the CPU.

There is no separate kernel declaration in this example. Supported operations and GPU restrictions are documented in the [GPU guide](docs/games/gpu.md).

For CPU concurrency, Cypra also provides `spawn` and channels. Conflicting accesses in parallel code are compile errors: 0.2.0, 0.2.2 and 0.2.3 close the gaps that are known of in earlier versions. Where only the running program can tell whether two names mean the same list, the loop looks before it starts and raises `RuntimeError` or runs its iterations in order. C code is not looked into: an `extern` function is refused in parallel code until its declaration says `threadsafe`, and this word is believed, like `@gpu(races=True)`. If a data race gets through anyway, it is a bug that we want to know about. See the [specification](docs/SPEC.md#11-concurrency-without-data-races).

## Benchmarks

Performance is one of Cypra's main goals, but a benchmark is only useful when its scope and limitations are clear. These are our own measurements from **December 26, 2026**, not independently verified results.

| Comparison | Reported speedup |
|---|---:|
| CPython 3.12 — plain Python workloads | 136× |
| PyPy — plain Python workloads | 8.0× |
| Codon — plain Python workloads | 3.3× |
| CPython with NumPy — NumPy workloads | 4.8× |
| Numba — the same programs with `@njit` | 2.9× |
| Numba — rewritten for speed | 0.51× |
| C++ — LangArena, Linux | 1.94× |
| Rust — LangArena, Linux | 1.91× |
| Goose — LangArena, Linux | 1.18× |

The first six results are geometric means from the Windows comparisons below. The plain Python suite includes a matrix multiplication optimization; excluding that benchmark, Cypra's reported speedups are 111× over CPython, 7.3× over PyPy and 2.9× over Codon.

**These are workload-specific results, not a claim that Cypra is universally faster than any of these languages.** Expert-optimized C++, Numba code rewritten for speed, and Goose win many tests.

### Methodology

Programs were run in turns at least five times each (twice for slow CPython programs), with the fastest run used. A ratio is the competitor's execution time divided by Cypra's: 2.00 means Cypra took half the time; 0.50 means it took twice as long. Initial compilation is excluded.

See [benchmark sources and instructions](bench/README.md) and [full results](bench/RESULTS.md) for the machines, individual timings and methodology.

### Python, PyPy and Codon

Ten files with 18 workloads were run on one CPU core of a Windows laptop: ten workloads in plain Python and eight with NumPy. Cypra, Codon and CPython ran the same source files; for PyPy, the NumPy-dependent parts were removed. All of them produced matching results.

| Plain Python, ms | Cypra | Codon | PyPy | CPython |
|---|---:|---:|---:|---:|
| matrix product, three loops \* | **6.2** | 72.4 | 107 | 5,238 |
| inverse of a matrix | **8.2** | 31.6 | 51.0 | 2,107 |
| Fourier transform | **42.9** | 74.8 | 153 | 6,485 |
| planets (n-body) | **130** | 136 | 1,242 | 13,248 |
| ray tracer | **37.3** | 132 | 202 | 8,615 |
| spectral norm | **133** | 175 | 299 | 24,595 |
| neural network, training | **35.4** | 43.7 | 201 | 3,025 |
| binary trees | **9.6** | 105 | 179 | 1,528 |
| counting words | **24.2** | 100 | 183 | 329 |
| lists of lists | **19.4** | 147 | 566 | 1,545 |

| With NumPy, ms | Cypra | Codon | CPython and NumPy |
|---|---:|---:|---:|
| matrix product | **38.2** | 43.4 | 43.7 |
| broadcasting, rows | **29.9** | 70.6 | 412 |
| broadcasting, all pairs | **50.3** | 57.6 | 167 |
| a polynomial over an array | **22.6** | 27.8 | 737 |
| a formula with a root | **19.3** | 22.3 | 321 |
| inverse of a matrix | **14.8** | 18.9 | 19.0 |
| Fourier transform | **59.1** | 100 | 153 |
| neural network, training | **119** | 149 | 332 |

| Libraries: Cypra's own against Python's | ratio | rows won |
|---|---:|---:|
| NumPy: operations on whole arrays | 3.04 | 30 of 38 |
| NumPy: linear algebra, Fourier transforms, random numbers | 0.99 | 10 of 18 |
| Python's standard library (`re`, `heapq`, `datetime` ...) | 6.84 | 15 of 17 |
| `json` and `csv` | 5.39 | 8 of 8 |

\* Cypra recognizes matrix multiplication and substitutes a specialized kernel in this test. This optimization is not representative of every workload.

Python wins the `sha256` and `md5` comparisons and is approximately tied in linear algebra, where NumPy uses OpenBLAS. Cypra does not yet have a PyTorch- or JAX-equivalent library.

### Numba

[Numba](https://numba.pydata.org) compiles single functions of a Python program. It cannot run the files above as they are: lists of numbers and objects have to become arrays, named tuples or its own classes. So there are two versions for it: [the same programs](bench/python/numba/) with `@njit` and as few other changes as possible, and [versions rewritten for speed](bench/python/numba_fast/), with other data layouts, `fastmath` and loops unrolled by hand. All ran on the same single core; compiling is not counted for either side (Numba 0.68.1: 1 to 5 seconds for each program, at every start unless it is cached). This race ran at a busier time than the tables above, so compare its numbers with one another only.

**Cypra is 2.9× as fast as the first versions (16 of 18 rows won). The rewritten versions are 2.0× as fast as Cypra, which won 1 of 18 rows against them.**

| ms | Cypra | Numba, same program | Numba, rewritten for speed |
|---|---:|---:|---:|
| matrix product, three loops \* | 8.9 | 15.4 | **5.6** |
| inverse of a matrix | 10.9 | 22.0 | **6.1** |
| Fourier transform | 49.0 | 74.7 | **35.8** |
| planets (n-body) | 154 | 177 | **105** |
| ray tracer | 43.2 | 87.9 | **23.2** |
| spectral norm | 142 | 166 | **49.3** |
| neural network, training | 33.7 | 28.0 | **9.6** |
| binary trees | 9.4 | 424 | **7.3** |
| counting words | 23.3 | 480 | **9.4** |
| lists of lists | 18.6 | 267 | **3.5** |
| matrix product (NumPy) | 49.1 | 50.1 | **46.5** |
| broadcasting, rows (NumPy) | 34.4 | 271 | **8.3** |
| broadcasting, all pairs (NumPy) | 56.7 | 104 | **4.9** |
| a polynomial over an array (NumPy) | 24.8 | 116 | **16.4** |
| a formula with a root (NumPy) | 20.6 | 103 | **18.5** |
| inverse of a matrix (NumPy) | 18.5 | 18.5 | **16.0** |
| Fourier transform (NumPy) | **66.4** | 153 | 79.0 |
| neural network, training (NumPy) | 112 | 141 | **80.1** |

### LangArena: 50 benchmarks against Goose, C++ and Rust

[LangArena](https://github.com/kostya/LangArena) provides 50 benchmark workloads. We built the collection's competitor implementations without changing their sources, using three Goose configurations and two C++ configurations; the fastest build for each row was used. C++ and Rust were measured on Linux for this comparison.

| Against | Cypra quicker | equal | Cypra slower | ratio | without 5 rows*: quicker / equal / slower, ratio | memory on average: Cypra and rival |
|---|---:|---:|---:|---:|---|---:|
| Goose, Linux | 17 | 7 | 26 | 1.18 | 12 / 7 / 26, 0.93 | 49 and 25 MB |
| C++, Linux | 29 | 7 | 14 | 1.94 | 24 / 7 / 14, 1.61 | 49 and 29 MB |
| Rust, Linux | 33 | 4 | 13 | 1.91 | 28 / 4 / 13, 1.60 | 49 and 29 MB |
| Goose, Windows | 14 | 5 | 31 | 1.20 | 9 / 5 / 31, 0.90 | 51 and 27 MB |

\* Five rows benefit from Cypra's compiler recognition of matrix multiplication or CRC patterns. The table also reports the results with those rows excluded to show how sensitive the aggregate is to specialized optimizations.

Cypra uses more memory on average in this comparison. Goose also wins more individual rows than Cypra. [See all 50 results, including losses](bench/ARENA.md).

### GPU, numerical libraries and additional language comparisons

| Comparison | Rival | ratio | rows won |
|---|---|---:|---:|
| Loops on a graphics card, Tesla T4 | the best CUDA C++ of each row | 1.48 | 7 of 11 |
| the same on an L4 | the best CUDA C++ of each row | 1.26 | 7 of 11 |
| 22 ordinary programs, Linux | C++ | 2.67 | 21 of 22 |
|  | C++ expert | 0.68 | 3 of 16 |
|  | Rust | 2.42 | 19 of 22 |
|  | Codon | 3.63 | 12 of 12 |
| 22 ordinary programs, Windows | C++ | 2.09 | 17 of 22 |
|  | C++ expert | 0.55 | 0 of 22 |
|  | Rust | 1.98 | 19 of 22 |
| Seven small programs in seven languages, Windows | C | 2.31 | 5 of 7 |
|  | C, for this processor | 2.20 | 4 of 7 |
|  | Rust | 2.62 | 5 of 7 |
|  | Go | 2.96 | 7 of 7 |
|  | Java | 7.41 | 7 of 7 |
|  | Node | 4.33 | 7 of 7 |
|  | CPython | 57.92 | 7 of 7 |
| The 16 programs of the Goose project, Linux | Goose | 1.30 | 10 of 16 |
|  | Goose, clang | 1.36 | 13 of 16 |
|  | C++ idiomatic | 3.28 | 16 of 16 |
|  | C++ expert | 1.60 | 15 of 16 |
|  | C++ expert, `-march=native` | 1.57 | 15 of 16 |
|  | Rust | 1.53 | 15 of 16 |
| The 16 programs of the Goose project, Windows | Goose | 0.98 | 7 of 16 |
|  | C++ idiomatic | 2.65 | 15 of 16 |
|  | C++ expert | 1.07 | 9 of 16 |
|  | Rust | 1.15 | 11 of 16 |
|  | Goose, clang | 1.02 | 8 of 16 |
| Matrix products on one core: OpenBLAS | OpenBLAS | 1.08 | 21 of 26 |
| Matrix products on 24 threads: OpenBLAS | OpenBLAS | 1.94 | 16 of 16 |
| Six loops of numbers: C++ and OpenMP | C++ | 1.86 | 3 of 6 |
|  | C++ with OpenMP | 1.91 | 3 of 6 |
| A chess engine: C++ | C++ | 0.83 | 0 of 1 |
|  | C++, for this processor | 0.83 | 0 of 1 |

Expert-optimized C++ remains a strong baseline: Cypra wins none of the 22 Windows workloads against it and only 3 of the 16 measured expert comparisons on Linux. The substantial speedups over ordinary C++ and Rust are largely associated with memory management and string processing.

For the 22-program suite, the seven small programs and the GPU comparisons, we also wrote the competitor implementations. More experienced developers may be able to improve those versions. Platform-specific allocators and Cypra's use of large pages on Linux also affect the results.

**Want to challenge these numbers?** Run the [benchmarks](bench/README.md) yourself, inspect the [complete results](bench/RESULTS.md), or open an issue with your own measurements.

## Testing and reliability

The following checks were completed before this release:

| Check | Result |
|---|---|
| complete test suite, Windows / Linux | 1,349 of 1,349 / 1,348 of 1,348 |
| random programs in which a task reads a global variable while others change, 500 programs, Linux | 105 with a data race: all refused; 337 of 395 without one: accepted |
| the same programs with loops on all cores (`--cores`), Linux, 0.1.2 | 968 of 968 |
| a garbage collection at every allocation (less often where that takes too long), 817 programs, Linux | no wrong result |
| damaged input for every parser of the library, 24 runs, half of them under the address sanitizer | no crash |
| tests of loops on the graphics card, on a Tesla T4 (CUDA) | 180 of 180 |
| examples in the documentation of [TheAlgorithms/Python](https://github.com/TheAlgorithms/Python) | 7,981 of 10,075 give the same as CPython (79.2 %) |

The compatibility experiment using examples from TheAlgorithms/Python is not a measure of general Python package compatibility. Most non-matching examples were rejected by the type checker. Of the 206 examples that produced different output, 185 differed only in integer-versus-floating-point formatting, such as `3` and `3.0`.

These checks are useful evidence, not a guarantee of correctness or production readiness. Please report reproducible bugs through [GitHub Issues](https://github.com/6bjjjj/cypra/issues).

## Commands

| Command | What it does |
|---|---|
| `cypra run file.cyp [args]` | compile and run (reuses cached builds when unchanged) |
| `cypra build file.cyp [-o out]` | make a standalone executable |
| `cypra check file.cyp` | type-check only |
| `cypra test file.cyp` | run the `test "...":` blocks |
| `cypra fmt [--check] path...` | format files and folders |
| `cypra repl` | interactive session |
| `cypra info` | the processor and the graphics card as Cypra sees them |
| `cypra prepare` | compile the runtime ahead of the first program (after installing) |
| `cypra new name` | start a project |
| `cypra lsp` | language server for editors; [tools/vscode](tools/vscode/README.md) is the extension for VS Code |

Options: `--debug` (full call stack in error reports, no optimisation), `--native` (use every instruction of this CPU), `--emit-c`, `-v`.

## Cypra compared with Python and Rust

| | Python | Rust | Cypra |
|---|---|---|---|
| Type annotations | optional, checked by separate tools such as mypy | generally required in function signatures | optional, always checked |
| `None` / null errors | at run time | compile time | compile time where a type is written `T?`, otherwise at run time |
| Memory management | reference counting + GC | ownership, borrow checker | tracing GC, nothing to write |
| Integer overflow | big integers | panics in debug builds; wraps in release builds unless the checks are switched on | raises `OverflowError` |
| Data races | possible; the GIL protects the interpreter, not the logic of a program | safe code has none: compile time | refused at compile time, for some lists [when the loop starts](docs/SPEC.md#11-concurrency-without-data-races) |
| Output | needs an interpreter | executable | executable |

## Status and limitations

Cypra 0.2 is an experimental language, intended for exploration, testing and feedback rather than critical production workloads. Syntax, APIs and implementation details may change.

- **Platforms:** developed on Windows x86-64 with GCC 16 and tested on Linux x86-64 with GCC 13. macOS and ARM code paths exist but are untested.
- **Python compatibility:** Cypra is an independent language, not a Python implementation. PyPI packages do not run on it. Dynamic features such as `eval` and runtime-defined attributes are not supported; variables and containers have fixed types.
- **Numerical types:** `int` is 64-bit. Arbitrary-precision integers are available through `bigint.BigInt`, with additional cost.
- **Ecosystem:** the [standard library](docs/LIBRARY.md) has more than 120 modules, including HTTPS support through `requests`. There is no package manager or database support yet.
- **Compilation:** the first execution of a program can take seconds because `cypra run` invokes GCC.

## Documentation

- [Tutorial](docs/TUTORIAL.md) — learn the language, including a comparison for Python developers.
- [Standard library](docs/LIBRARY.md) — module reference and examples.
- [Language specification](docs/SPEC.md) — syntax, semantics and implementation guarantees.
- [Differences from Python](docs/SPEC.md#16-differences-from-python) — what to expect when porting code.
- [GPU programming](docs/games/gpu.md) — supported GPU operations and restrictions.
- [Example programs](examples/) — explore working code.
- [Benchmark guide](bench/README.md) — reproduce the measurements.

## Build from source

Install [Rust](https://rustup.rs) and GCC. On Windows, GCC can be installed with `winget install BrechtSanders.WinLibs.POSIX.UCRT`.

```sh
cd compiler
cargo build --release
```

The resulting executable is `compiler/target/release/cypra` (`cypra.exe` on Windows), with the runtime and standard library embedded. Add it to your PATH.

### Update or uninstall

To update Cypra, run the original installer again.

**Windows:**

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/6bjjjj/cypra/main/install.ps1))) -Uninstall
```

**Linux:**

```sh
curl -fsSL https://raw.githubusercontent.com/6bjjjj/cypra/main/install.sh | sh -s -- --uninstall
```

## Repository layout and development

| Folder | Content |
|---|---|
| `compiler/` | the compiler, in Rust without dependencies: lexer, parser, type checker, C generator, tools |
| `runtime/` | garbage collector, strings, containers, files, threads, in C |
| `std/` | the standard library, written in Cypra; headers in C for the system, the graphics card and a few inner loops |
| `tests/` | language, library, tools and installer tests; see below |
| `install.ps1`, `install.sh` | the installers; `tools/release.py` makes the files that they download |
| `tools/vscode/` | extension for Visual Studio Code |
| `docs/`, `examples/`, `bench/` | documentation, small programs, benchmarks |

To run the development tests, place a compiler in `build/bin` using `tools/publish.sh`, or set `CYPRA` to point to an existing compiler:

```
python tests/run.py             # language, regressions, rejected programs, standard library; py_* must match Python's output
python tests/cards.py           # on Linux: Mesa's software card plays fourteen kinds of graphics cards
python tests/gpu_fuzz.py 1 20   # random loops, on the graphics card and on the processor
python tests/docs.py            # every program and every library name in the documentation
bash tests/tools/run_all.sh     # formatter, interactive session, language server, VS Code extension
python tests/tools/install_test.py compiler/target/release/cypra    # the installer of this system, in an invented home
```

## How Cypra was built

Cypra is an AI-assisted project. Most of the compiler, standard library, tests and documentation were written with the help of Claude. The project uses tests, benchmarks and reproducible results to evaluate the implementation.

## Try it and help improve it

Cypra is at a stage where real-world feedback matters. If you are curious about programming languages, compiler design, numerical computing or GPU programming, try porting a small program and see how it behaves.

- Found a bug or unexpected result? [Open an issue](https://github.com/6bjjjj/cypra/issues) with a minimal example.
- Have a faster benchmark implementation? Share it, especially if it exposes a weakness in Cypra's comparisons.
- Have ideas for the language or standard library? Feedback and contributions are welcome.

If you find the project interesting, consider starring the repository so you can follow its development.

## License

Cypra is released under the [MIT License](LICENSE). See [NOTICE](NOTICE) for attribution relating to test data and benchmark programs from other projects.
