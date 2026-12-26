# LangArena: the complete program against Goose, C++ and Rust

[LangArena](https://github.com/kostya/LangArena) has fifty benchmarks in one program. This is our version in Cypra ([`arena/`](arena/)) against those of the collection in [Goose](https://github.com/aardappel/goose), C++ and Rust, whose sources we did not change. We built and ran all of them ourselves; no number was taken from the site of LangArena. Where the other versions have objects that refer to one another, ours have them, too.

**In short, on Linux:** against Goose, Cypra is quicker in 17 rows and slower in 26; against C++ quicker in 29 and slower in 14; against Rust quicker in 33 and slower in 13. Cypra needs 49 MB of memory on average, Goose 25, C++ 29 and Rust 29.

## Linux

A server with 6 virtual cores of an AMD EPYC, Ubuntu 24.04. The programs ran in turns, 7 times each, on the same core, three rows at a time; the rows with threads alone and on all cores. The shortest time counts. Every result was checked by the program itself. Less than 5 % apart counts as equal. The server had other work, too (a load of 1 to 15 at the beginning of the rounds); the first five rounds and two that were run an hour later agree within 3 % in every ratio of the table. How they were built:

- Cypra: its usual options, GCC 13.
- Goose 2026.6 makes C code: with clang 16 and `-O2`, with clang 16 and `-O3`, and with GCC 13 and `-O2`.
- C++: `make prod` of the collection (`-O2`), once with GCC 13 and once with clang 16; simdjson 5.3, RE2 2023-03-01.
- Rust 1.97: `cargo build --release`, as in the collection.

Where there are several builds, the quickest one counts, for each row anew, because the C compiler makes a large difference in some of them.

| All 50 rows, against | Cypra quicker | equal | Cypra slower | ratio |
|---|---:|---:|---:|---:|
| Goose | 17 | 7 | 26 | 1.18 |
| C++ | 29 | 7 | 14 | 1.94 |
| Rust | 33 | 4 | 13 | 1.91 |

| Without the 5 marked rows, against | Cypra quicker | equal | Cypra slower | ratio |
|---|---:|---:|---:|---:|
| Goose | 12 | 7 | 26 | 0.93 |
| C++ | 24 | 7 | 14 | 1.61 |
| Rust | 28 | 4 | 13 | 1.60 |

The ratio is the geometric mean of the rival's time divided by Cypra's: above 1, Cypra is quicker.

**The marked rows (\*) need a word.** Cypra's compiler recognises the three nested loops of a matrix product, and the loop of a CRC over bytes, and puts a kernel with vector instructions in their place. The programs contain the plain loops, and this happens in every program, not only here. But it is another algorithm than the one that was written down, so the second table says what is left without these rows. In `CLBG::Mandelbrot` the compiler works on several pixels at the same time; the operations for each pixel are those that were written.

## Windows, against Goose

Laptop: AMD Ryzen AI 9 HX 370, Windows 11, the same builds with GCC 16 in place of GCC 13; 5 rounds in turns on one core; other programs used 12 to 25 % of the processor. C++ and Rust are not in this table: there they get their memory from the allocator of Windows, which made them much slower than on Linux in our first round, and that would say more about Windows than about the languages.

| Against Goose | Cypra quicker | equal | Cypra slower | ratio |
|---|---:|---:|---:|---:|
| all 50 rows | 14 | 5 | 31 | 1.20 |
| without the 5 marked rows | 9 | 5 | 31 | 0.90 |

## All rows

Seconds; then the most memory that the process had on Linux, in MB. The quickest of the four on Linux is bold.

| Row | Cypra | Goose | C++ | Rust | MB: Cypra | Goose | C++ | Rust | Windows: Cypra | Goose |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Hash::CRC32 \* | **0.008** | 0.769 | 0.773 | 0.230 | 4 | 4 | 6 | 5 | 0.007 | 0.677 |
| Matmul::Single \* | **0.475** | 3.710 | 3.767 | 5.168 | 37 | 27 | 29 | 28 | 0.312 | 5.041 |
| Sort::Self | **0.085** | 0.378 | 1.296 | 0.460 | 11 | 6 | 8 | 8 | 0.082 | 0.303 |
| Matmul::T4 \* | **0.187** | 1.020 | 1.113 | 1.284 | 59 | 102 | 29 | 29 | 0.168 | 1.940 |
| Matmul::T16 \* | **0.175** | 0.904 | 0.871 | 1.004 | 53 | 176 | 29 | 29 | 0.112 | 0.805 |
| Matmul::T8 \* | **0.189** | 0.861 | 0.939 | 1.045 | 56 | 126 | 29 | 29 | 0.135 | 1.215 |
| Binarytrees::Obj | 0.317 | **0.187** | 1.832 | 5.871 | 69 | 26 | 69 | 68 | 0.239 | 0.147 |
| Etc::Words | **0.272** | 0.567 | 1.578 | 1.264 | 7 | 4 | 6 | 5 | 0.187 | 0.493 |
| CLBG::Mandelbrot | **0.248** | 0.848 | 0.880 | 0.924 | 7 | 5 | 7 | 6 | 0.171 | 0.848 |
| Graph::AStar | 0.606 | **0.459** | 4.200 | 4.751 | 128 | 64 | 82 | 82 | 0.420 | 0.325 |
| Template::Regex | **1.247** | 1.711 | 7.541 | 5.111 | 69 | 27 | 34 | 40 | 0.882 | 0.777 |
| Etc::CacheSimulation | **0.363** | 1.522 | 0.967 | 0.881 | 11 | 3 | 5 | 4 | 0.249 | 1.268 |
| Template::Parse | **0.659** | 1.227 | 2.833 | 2.099 | 123 | 27 | 33 | 39 | 0.395 | 0.387 |
| Calculator::Interpreter | **0.287** | 0.439 | 1.040 | 0.949 | 30 | 12 | 27 | 51 | 0.239 | 0.384 |
| Etc::LogParser | 0.185 | **0.183** | 0.930 | 0.338 | 13 | 9 | 17 | 12 | 0.200 | 0.166 |
| CSV::Parse | 0.546 | **0.538** | 1.989 | 0.980 | 23 | 12 | 19 | 13 | 0.438 | 0.409 |
| Compress::BWTEncode | **0.292** | 0.333 | 1.145 | 0.374 | 15 | 5 | 7 | 8 | 0.307 | 0.286 |
| Hash::SHA256 | 0.500 | **0.478** | 1.056 | 1.084 | 4 | 4 | 6 | 5 | 0.460 | 0.478 |
| CLBG::Spectralnorm | **0.529** | 0.843 | 0.843 | 0.855 | 4 | 3 | 5 | 4 | 0.595 | 0.839 |
| Graph::BFS | **1.453** | 1.811 | 2.492 | 2.728 | 122 | 65 | 79 | 79 | 1.135 | 0.993 |
| Calculator::Ast | 0.261 | **0.127** | 0.666 | 0.758 | 38 | 5 | 18 | 19 | 0.198 | 0.113 |
| Base64::Decode | 0.142 | 0.300 | **0.118** | 0.210 | 9 | 5 | 6 | 5 | 0.113 | 0.193 |
| Distance::NGram | 0.370 | **0.291** | 0.823 | 0.474 | 11 | 4 | 6 | 4 | 0.322 | 0.246 |
| Binarytrees::Arena | 0.327 | **0.200** | 1.450 | 0.257 | 29 | 26 | 52 | 28 | 0.293 | 0.161 |
| Etc::TextRaytracer | **0.875** | 0.908 | 1.230 | 0.950 | 3 | 2 | 5 | 4 | 0.780 | 0.779 |
| Json::ParseDom | 0.252 | 0.111 | **0.083** | 2.722 | 15 | 7 | 11 | 20 | 0.196 | 0.098 |
| Compress::LZWDecode | 0.273 | **0.096** | 0.683 | 0.472 | 20 | 144 | 11 | 9 | 0.219 | 0.100 |
| Etc::GameOfLife | 1.013 | **0.513** | 1.269 | 2.313 | 51 | 11 | 31 | 46 | 0.911 | 0.424 |
| Graph::DFS | 1.515 | **1.497** | 1.787 | 1.774 | 122 | 61 | 79 | 79 | 1.099 | 1.118 |
| Base64::Encode | 0.162 | 0.224 | **0.126** | 0.191 | 7 | 4 | 6 | 5 | 0.154 | 0.204 |
| Compress::ArithDecode | 1.026 | **0.859** | 0.983 | 1.510 | 4 | 3 | 5 | 4 | 0.804 | 0.756 |
| Etc::Sieve | 0.938 | 0.977 | **0.928** | 0.977 | 7 | 5 | 8 | 6 | 0.753 | 0.798 |
| Sort::Quick | 1.548 | **1.514** | 1.546 | 1.529 | 9 | 6 | 8 | 7 | 1.275 | 1.216 |
| Compress::HuffDecode | 0.515 | **0.454** | 0.483 | 0.585 | 8 | 7 | 10 | 9 | 0.383 | 0.356 |
| CLBG::Fannkuchredux | 1.366 | 1.283 | 1.422 | **1.254** | 3 | 2 | 5 | 4 | 1.365 | 1.081 |
| Etc::NeuralNet | 1.089 | 0.988 | **0.975** | 1.140 | 3 | 3 | 5 | 4 | 0.916 | 0.837 |
| CLBG::Nbody | 1.149 | 1.025 | 1.185 | **1.019** | 3 | 2 | 5 | 4 | 1.059 | 0.977 |
| Json::Generate | 0.328 | 0.296 | 0.341 | **0.285** | 21 | 6 | 17 | 13 | 0.273 | 0.245 |
| Distance::Jaro | 1.350 | **1.148** | 1.432 | 1.166 | 3 | 2 | 5 | 4 | 1.128 | 0.880 |
| Brainfuck::Recursion | 1.526 | 1.358 | **1.168** | 1.536 | 3 | 2 | 5 | 4 | 1.299 | 1.129 |
| Compress::BWTDecode | 0.582 | 0.521 | **0.471** | 0.488 | 58 | 33 | 28 | 43 | 0.515 | 0.470 |
| Compress::ArithEncode | 1.377 | **1.042** | 1.269 | 1.178 | 6 | 3 | 5 | 4 | 1.180 | 0.864 |
| Compress::LZWEncode | 0.802 | **0.471** | 0.980 | 0.642 | 10 | 15 | 6 | 5 | 0.615 | 0.384 |
| Sort::Merge | 1.722 | **1.037** | 1.387 | 2.013 | 11 | 7 | 9 | 8 | 1.506 | 0.969 |
| Json::ParseMapping | 0.342 | 0.253 | **0.165** | 0.430 | 15 | 9 | 20 | 16 | 0.266 | 0.177 |
| Compress::HuffEncode | 0.774 | **0.501** | 0.590 | 0.651 | 13 | 4 | 6 | 5 | 0.628 | 0.483 |
| Maze::Generator | 1.306 | **0.467** | 1.362 | 1.213 | 234 | 53 | 171 | 171 | 0.971 | 0.326 |
| Maze::BFS | 2.066 | **0.682** | 1.646 | 1.555 | 582 | 58 | 177 | 180 | 1.375 | 0.331 |
| Maze::AStar | 3.369 | **1.342** | 2.476 | 2.009 | 280 | 76 | 192 | 192 | 2.102 | 0.667 |
| Brainfuck::Array | 2.334 | 1.379 | 1.213 | **1.146** | 3 | 3 | 5 | 4 | 1.596 | 0.987 |
