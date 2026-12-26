# Benchmark results

Version 0.1.0, measured on 26 December 2026. **A ratio is the time of the rival divided by the time of Cypra: 2.00 means that Cypra needs half the time, 0.50 that it needs twice the time.** Ratios are joined with the geometric mean. Every program runs five times, the languages in turns on the same cores; the quickest run counts. Every row checks that both sides give the same result, except the NumPy tables, whose programs print times only.

What to keep in mind:

- These are our own measurements. For the 22 programs, the seven small ones, the loops and the chess engine we wrote the rivals' versions, too. We tried to be fair, but somebody who knows C++ or Rust better may write quicker ones. The programs of the other collections come from their authors.
- In the collections, `Cypra` is mostly a plain translation of the usual program, while a part of Goose's own versions were written by an expert with another algorithm or data layout. For those programs we wrote a second version with the same methods; it is the column `Cypra, tuned`. Both columns are there, so nobody has to believe that one of them is the fair one.
- **C++ written by an expert is quicker than Cypra** in all of the 22 programs on Windows, and in 13 of 16 on Linux. The large ratios against ordinary C++ and Rust come mostly from memory management and strings, not from loops of numbers.
- The machines were not quite idle: other programs used 11 to 26 % of the processor. That is why the quickest run counts and not the mean.
- On Windows, C++, C and Rust get their memory from the allocator of the system, which is slow there. On Linux, Cypra asks the system for large pages, which is a part of its lead there. `binary_trees` shows both: 15 times as fast as ordinary C++ on Windows, 8 times on Linux.
- Compile time is not part of the numbers. A first build takes seconds; see the README.

| Machine | |
|---|---|
| laptop | AMD Ryzen AI 9 HX 370 (24 threads), 32 GB, Windows 11, GCC 16.2, rustc 1.97, Go 1.27, OpenJDK 21, Node 24.20, CPython 3.12.10, NumPy 2.5.4, PyPy 8.1.1, Codon 0.20.9 |
| server | AMD EPYC, 6 virtual cores, Ubuntu 24.04, GCC 13.3, rustc 1.97 |

Goose is version 2026.6 on both.

## Summary

| Comparison | Rival | Cypra as written | rows won | Cypra, tuned | rows won |
|---|---|---:|---:|---:|---:|
| LangArena, all fifty rows, Linux | Goose | 1.18 | 17 of 50, 7 equal |  |  |
|  | C++ | 1.94 | 29 of 50, 7 equal |  |  |
|  | Rust | 1.91 | 33 of 50, 4 equal |  |  |
| the same without 5 rows whose loops the compiler replaces by a kernel | Goose | 0.93 | 12 of 45, 7 equal |  |  |
|  | C++ | 1.61 | 24 of 45, 7 equal |  |  |
|  | Rust | 1.60 | 28 of 45, 4 equal |  |  |
| LangArena, all fifty rows, Windows | Goose | 1.20 | 14 of 50, 5 equal |  |  |
| the same without the 5 rows | Goose | 0.90 | 9 of 45, 5 equal |  |  |
| The 16 programs of the Goose project, Linux | Goose | 1.30 | 10 of 16 | 1.68 | 15 of 16 |
| The 16 programs of the Goose project, Linux | Goose, clang | 1.36 | 13 of 16 | 1.75 | 16 of 16 |
| The 16 programs of the Goose project, Linux | C++ idiomatic | 3.28 | 16 of 16 | 4.21 | 16 of 16 |
| The 16 programs of the Goose project, Linux | C++ expert | 1.60 | 15 of 16 | 2.06 | 16 of 16 |
| The 16 programs of the Goose project, Linux | C++ expert, `-march=native` | 1.57 | 15 of 16 | 2.02 | 16 of 16 |
| The 16 programs of the Goose project, Linux | Rust | 1.53 | 15 of 16 | 1.96 | 16 of 16 |
| The 16 programs of the Goose project, Windows | Goose | 0.98 | 7 of 16 | 1.17 | 13 of 16 |
| The 16 programs of the Goose project, Windows | C++ idiomatic | 2.65 | 15 of 16 | 3.17 | 16 of 16 |
| The 16 programs of the Goose project, Windows | C++ expert | 1.07 | 9 of 16 | 1.29 | 15 of 16 |
| The 16 programs of the Goose project, Windows | Rust | 1.15 | 11 of 16 | 1.38 | 15 of 16 |
| The 16 programs of the Goose project, Windows | Goose, clang | 1.02 | 8 of 16 | 1.22 | 15 of 16 |
| 22 ordinary programs, Linux | C++ | 2.67 | 21 of 22 |  |  |
| 22 ordinary programs, Linux | C++ expert | 0.68 | 3 of 16 |  |  |
| 22 ordinary programs, Linux | Rust | 2.42 | 19 of 22 |  |  |
| 22 ordinary programs, Linux | Codon | 3.63 | 12 of 12 |  |  |
| 22 ordinary programs, Windows | C++ | 2.09 | 17 of 22 |  |  |
| 22 ordinary programs, Windows | C++ expert | 0.55 | 0 of 22 |  |  |
| 22 ordinary programs, Windows | Rust | 1.98 | 19 of 22 |  |  |
| Seven small programs in seven languages, Windows | C | 2.31 | 5 of 7 |  |  |
| Seven small programs in seven languages, Windows | C, for this processor | 2.20 | 4 of 7 |  |  |
| Seven small programs in seven languages, Windows | Rust | 2.62 | 5 of 7 |  |  |
| Seven small programs in seven languages, Windows | Go | 2.96 | 7 of 7 |  |  |
| Seven small programs in seven languages, Windows | Java | 7.41 | 7 of 7 |  |  |
| Seven small programs in seven languages, Windows | Node | 4.33 | 7 of 7 |  |  |
| Seven small programs in seven languages, Windows | CPython | 57.92 | 7 of 7 |  |  |
| Ten fields: Codon, PyPy, CPython | Codon | 2.24 | 18 of 18 |  |  |
| Ten fields: Codon, PyPy, CPython | PyPy | 7.98 | 10 of 10 |  |  |
| Ten fields: Codon, PyPy, CPython | CPython and NumPy | 30.61 | 18 of 18 |  |  |
| NumPy: whole arrays | NumPy | 3.04 | 30 of 38 |  |  |
| NumPy: linear algebra, FFT, random numbers | NumPy | 0.99 | 10 of 18 |  |  |
| Matrix products on one core: OpenBLAS | OpenBLAS | 1.08 | 21 of 26 |  |  |
| Matrix products on 24 threads: OpenBLAS | OpenBLAS | 1.94 | 16 of 16 |  |  |
| Six loops of numbers: C++ and OpenMP | C++ | 1.86 | 3 of 6 |  |  |
| Six loops of numbers: C++ and OpenMP | C++ with OpenMP | 1.91 | 3 of 6 |  |  |
| The standard library: CPython | CPython | 6.84 | 15 of 17 |  |  |
| json and csv: CPython | CPython | 5.39 | 8 of 8 |  |  |
| A chess engine: C++ | C++ | 0.83 | 0 of 1 |  |  |
| A chess engine: C++ | C++, for this processor | 0.83 | 0 of 1 |  |  |
| Loops on a graphics card, Tesla T4 | the best CUDA C++ of each row | 1.48 | 7 of 11 |  |  |
| the same on an L4 | the best CUDA C++ of each row | 1.26 | 7 of 11 |  |  |

## LangArena: the complete program

Fifty benchmarks against Goose, C++ and Rust, all rows: [ARENA.md](ARENA.md).

## The 16 programs of the Goose project, Linux

The benchmark of the [Goose language](https://github.com/aardappel/goose): its authors' programs in Goose, in C++ (written as usual, and by an expert) and in Rust. `Goose` and the others were built with GCC 13 and the options that the authors' own script chooses, `Goose, clang` is the quickest of all their versions built with clang 16. `Cypra` is the program as one writes it, `Cypra, tuned` the best version we wrote with the methods of the experts (arenas, small integers, no copies). Programs: [`bench/goose/`](goose/).

| Rival | Cypra as written | rows won | Cypra, tuned | rows won |
|---|---|---|---|---|
| Goose | 1.30 | 10 of 16 | 1.68 | 15 of 16 |
| Goose, clang | 1.36 | 13 of 16 | 1.75 | 16 of 16 |
| C++ idiomatic | 3.28 | 16 of 16 | 4.21 | 16 of 16 |
| C++ expert | 1.60 | 15 of 16 | 2.06 | 16 of 16 |
| C++ expert, `-march=native` | 1.57 | 15 of 16 | 2.02 | 16 of 16 |
| Rust | 1.53 | 15 of 16 | 1.96 | 16 of 16 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | Cypra, tuned | Goose | Goose, clang | C++ idiomatic | C++ expert | C++ expert, for this processor | Rust |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| sum | 47.9 | 45.3 | 81.4 | 79.5 | 141 | 93.5 | 92.9 | 84.1 |
| push | 60.7 | 44.2 | 117 | 112 | 145 | 126 | 122 | 120 |
| strlist | 138 | 71.6 | 122 | 127 | 267 | 147 | 145 | 141 |
| records | 163 | 163 | 151 | 176 | 415 | 285 | 295 | 317 |
| tree | 41.0 | 27.8 | 85.4 | 109 | 116 | 92.7 | 80.8 | 106 |
| interp | 10.3 | 8.25 | 9.71 | 10.5 | 20.8 | 15.6 | 14.0 | 11.6 |
| graph | 193 | 121 | 277 | 249 | 864 | 310 | 302 | 269 |
| words | 147 | 147 | 525 | 528 | 1,324 | 828 | 849 | 758 |
| particles | 215 | 211 | 225 | 227 | 271 | 223 | 219 | 225 |
| sexp | 763 | 375 | 729 | 736 | 2,073 | 992 | 981 | 859 |
| lru | 453 | 453 | 910 | 975 | 3,128 | 981 | 927 | 916 |
| scene | 60.3 | 48.9 | 92.8 | 94.1 | 408 | 114 | 118 | 87.9 |
| calc | 164 | 132 | 186 | 186 | 590 | 187 | 180 | 168 |
| bintrees | 64.1 | 47.5 | 55.1 | 70.0 | 399 | 75.6 | 72.1 | 85.2 |
| respond | 200 | 127 | 136 | 134 | 249 | 158 | 151 | 190 |
| blur | 20.6 | 20.6 | 26.0 | 26.4 | 102 | 29.2 | 33.4 | 28.1 |

</details>

## The 16 programs of the Goose project, Windows

The same programs, built with GCC 16; `Goose, clang` with clang 16. On Linux Cypra asks the system for large pages of memory, which is a part of its lead there; on Windows it does not. Programs: [`bench/goose/`](goose/).

| Rival | Cypra as written | rows won | Cypra, tuned | rows won |
|---|---|---|---|---|
| Goose | 0.98 | 7 of 16 | 1.17 | 13 of 16 |
| C++ idiomatic | 2.65 | 15 of 16 | 3.17 | 16 of 16 |
| C++ expert | 1.07 | 9 of 16 | 1.29 | 15 of 16 |
| Rust | 1.15 | 11 of 16 | 1.38 | 15 of 16 |
| Goose, clang | 1.02 | 8 of 16 | 1.22 | 15 of 16 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | Cypra, tuned | Goose | C++ idiomatic | C++ expert | Rust | Goose, clang |
|---|---:|---:|---:|---:|---:|---:|---:|
| sum | 77.1 | 70.3 | 73.0 | 102 | 90.8 | 76.3 | 77.4 |
| push | 74.8 | 69.3 | 71.1 | 91.9 | 72.7 | 75.9 | 68.9 |
| strlist | 122 | 93.4 | 118 | 200 | 114 | 139 | 120 |
| records | 167 | 167 | 151 | 261 | 208 | 317 | 180 |
| tree | 59.8 | 51.6 | 60.7 | 221 | 65.2 | 66.7 | 67.5 |
| interp | 27.8 | 26.7 | 29.6 | 42.6 | 29.6 | 30.7 | 29.8 |
| graph | 183 | 128 | 147 | 623 | 157 | 179 | 151 |
| words | 160 | 160 | 297 | 736 | 490 | 499 | 271 |
| particles | 291 | 250 | 244 | 286 | 241 | 250 | 251 |
| sexp | 812 | 432 | 638 | 2,035 | 664 | 722 | 667 |
| lru | 397 | 397 | 528 | 2,584 | 544 | 535 | 564 |
| scene | 91.8 | 69.7 | 104 | 481 | 111 | 96.8 | 102 |
| calc | 171 | 171 | 197 | 903 | 215 | 186 | 203 |
| bintrees | 91.7 | 62.3 | 63.4 | 957 | 65.1 | 95.0 | 83.8 |
| respond | 242 | 160 | 158 | 329 | 179 | 220 | 162 |
| blur | 43.9 | 42.8 | 46.2 | 111 | 46.2 | 47.8 | 43.4 |

</details>

## 22 ordinary programs, Linux

The programs of the next table on Linux, processor time. Six of the expert's programs need AVX-512, which this processor does not have. Codon compiles 12 of our 22 texts without a change; the others are left out for it. Programs: [`bench/suite/`](suite/).

| Rival | ratio | rows won |
|---|---|---|
| C++ | 2.67 | 21 of 22 |
| C++ expert | 0.68 | 3 of 16 |
| Rust | 2.42 | 19 of 22 |
| Codon | 3.63 | 12 of 12 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | Cypra --native | C++ ordinary | C++ expert, for this processor | Rust | Codon |
|---|---:|---:|---:|---:|---:|---:|
| binary_trees | 134 | 131 | 1,061 | 89.5 | 1,610 | – |
| sieve | 345 | 349 | 486 | 172 | 608 | – |
| sort_records | 168 | 165 | 795 | 262 | 807 | – |
| hash_count | 161 | 159 | 1,645 | 77.0 | 473 | 984 |
| graph_bfs | 615 | 630 | 1,178 | 445 | 1,314 | 1,657 |
| chess | 253 | 266 | 321 | 194 | 338 | – |
| gpt_train | 1,254 | 1,244 | 4,719 | 1,087 | 3,329 | – |
| raytracer | 517 | 499 | 659 | 422 | 688 | – |
| vm | 369 | 373 | 394 | 187 | 316 | – |
| list_comprehensions | 260 | 263 | 814 | – | 716 | 850 |
| dict_of_lists | 922 | 939 | 2,543 | 107 | 2,316 | – |
| string_builder | 314 | 290 | 966 | – | 941 | 2,180 |
| matmul | 819 | 797 | 2,420 | – | 2,598 | 1,639 |
| tak | 444 | 454 | 495 | 381 | 865 | 898 |
| nbody | 390 | 389 | 427 | – | 275 | 459 |
| spectral_norm | 99.2 | 100 | 390 | 95.0 | 385 | 408 |
| mandelbrot | 168 | 161 | 641 | – | 665 | 648 |
| fannkuch_redux | 233 | 225 | 225 | – | 226 | 1,367 |
| words | 148 | 130 | 999 | 167 | 600 | 1,338 |
| json_roundtrip | 146 | 149 | 326 | 73.5 | 371 | – |
| lexer | 221 | 231 | 843 | 158 | 322 | – |
| csv_stats | 213 | 199 | 967 | 228 | 1,138 | 754 |

</details>

## 22 ordinary programs, Windows

All versions were written for this project. `C++` is written as most people write it and built with `-O3`; `C++ expert` is the best we could do, with `-march=native`, vector instructions by hand and builds guided by a profile where that helped; `Rust` has no `unsafe`. `Cypra --native` is the same Cypra program built for this processor, the fair partner of `C++ expert`. Programs: [`bench/suite/`](suite/).

| Rival | ratio | rows won |
|---|---|---|
| C++ | 2.09 | 17 of 22 |
| C++ expert | 0.55 | 0 of 22 |
| Rust | 1.98 | 19 of 22 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | Cypra --native | C++ ordinary | C++ expert, for this processor | Rust |
|---|---:|---:|---:|---:|---:|
| binary_trees | 165 | 161 | 2,471 | 84.1 | 2,520 |
| sieve | 320 | 334 | 286 | 99.7 | 356 |
| sort_records | 219 | 224 | 772 | 208 | 617 |
| hash_count | 276 | 185 | 964 | 94.6 | 381 |
| graph_bfs | 500 | 495 | 678 | 285 | 651 |
| chess | 217 | 216 | 333 | 170 | 343 |
| gpt_train | 1,033 | 1,084 | 3,629 | 793 | 3,727 |
| raytracer | 606 | 541 | 545 | 341 | 743 |
| vm | 378 | 415 | 341 | 195 | 310 |
| list_comprehensions | 353 | 370 | 533 | 123 | 515 |
| dict_of_lists | 830 | 708 | 1,317 | 126 | 1,058 |
| string_builder | 345 | 328 | 997 | 189 | 851 |
| matmul | 703 | 709 | 1,942 | 509 | 2,455 |
| tak | 351 | 367 | 404 | 326 | 768 |
| nbody | 395 | 394 | 388 | 259 | 289 |
| spectral_norm | 122 | 126 | 329 | 120 | 418 |
| mandelbrot | 165 | 173 | 783 | 97.2 | 758 |
| fannkuch_redux | 290 | 317 | 238 | 62.4 | 249 |
| words | 162 | 159 | 841 | 135 | 402 |
| json_roundtrip | 169 | 163 | 297 | 88.1 | 351 |
| lexer | 172 | 178 | 395 | 113 | 240 |
| csv_stats | 266 | 274 | 607 | 138 | 751 |

</details>

## Seven small programs in seven languages, Windows

Written for this project as an ordinary programmer writes them. C and Rust are weak in `trees`, because they call the allocator of the system for every node. Programs: [`bench/src/`](src/).

| Rival | ratio | rows won |
|---|---|---|
| C | 2.31 | 5 of 7 |
| C, for this processor | 2.20 | 4 of 7 |
| Rust | 2.62 | 5 of 7 |
| Go | 2.96 | 7 of 7 |
| Java | 7.41 | 7 of 7 |
| Node | 4.33 | 7 of 7 |
| CPython | 57.92 | 7 of 7 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | C | C, for this processor | Rust | Go | Java | Node | CPython |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| tak | 85.6 | 97.8 | 83.8 | 120 | 146 | 572 | 303 | 2,964 |
| nbody | 313 | 271 | 252 | 275 | 385 | 600 | 418 | 24,560 |
| sieve | 215 | 201 | 203 | 206 | 225 | 988 | 381 | 4,962 |
| matmul | 42.6 | 78.6 | 63.7 | 207 | 174 | 666 | 387 | 21,425 |
| trees | 96.3 | 1,097 | 1,102 | 1,304 | 870 | 570 | 541 | 17,354 |
| sortf | 152 | 929 | 931 | 265 | 889 | 3,959 | 1,817 | 3,925 |
| words | 108 | 317 | 344 | 673 | 456 | 935 | 607 | 1,614 |

</details>

## Ten fields: Codon, PyPy, CPython

The same text for everybody. `CPython` uses NumPy with OpenBLAS, `PyPy` runs without NumPy, so it has no number for the parts that need it. Programs: [`bench/python/`](python/).

| Rival | ratio | rows won |
|---|---|---|
| Codon | 2.24 | 18 of 18 |
| PyPy | 7.98 | 10 of 10 |
| CPython and NumPy | 30.61 | 18 of 18 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | Codon | PyPy | CPython and NumPy |
|---|---:|---:|---:|---:|
| matmul: loops | 6.20 | 72.4 | 107 | 5,238 |
| matmul: numpy | 38.2 | 43.4 | – | 43.7 |
| broadcasting: rows | 29.9 | 70.6 | – | 412 |
| broadcasting: pairs | 50.3 | 57.6 | – | 167 |
| fusion: polynomial | 22.6 | 27.8 | – | 737 |
| fusion: root | 19.3 | 22.3 | – | 321 |
| inverse: loops | 8.17 | 31.6 | 51.0 | 2,107 |
| inverse: numpy | 14.8 | 18.9 | – | 19.0 |
| fft: loops | 42.9 | 74.8 | 153 | 6,485 |
| fft: numpy | 59.1 | 100 | – | 153 |
| nbody: steps | 130 | 136 | 1,242 | 13,248 |
| raytrace: picture | 37.3 | 132 | 202 | 8,615 |
| spectral: norm | 133 | 175 | 299 | 24,595 |
| network: loops | 35.4 | 43.7 | 201 | 3,025 |
| network: numpy | 119 | 149 | – | 332 |
| allocation: trees | 9.61 | 105 | 179 | 1,528 |
| allocation: words | 24.2 | 100 | 183 | 329 |
| allocation: lists | 19.4 | 147 | 566 | 1,545 |

</details>

## NumPy: whole arrays

The same text; NumPy 2.5.4 on one thread. Programs: [`bench/python/numpy_arrays.py`](python/numpy_arrays.py).

| Rival | ratio | rows won |
|---|---|---|
| NumPy | 3.04 | 30 of 38 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | NumPy |
|---|---:|---:|
| a*2+1 (1e6) | 0.167 | 2.37 |
| a+b (1e6) | 0.344 | 1.24 |
| a/b (1e6) | 0.364 | 1.23 |
| a+b int (1e6) | 0.187 | 1.25 |
| a*b int (1e6) | 0.214 | 1.27 |
| sqrt (1e6) | 0.464 | 1.50 |
| exp (1e6) | 2.30 | 3.03 |
| sin (1e6) | 4.25 | 4.95 |
| a**2 (1e6) | 0.187 | 1.32 |
| a**1.5 (1e6) | 10.4 | 11.5 |
| a>0.5 (1e6) | 0.110 | 0.078 |
| a[a>0.5] (1e6) | 0.705 | 5.04 |
| where (1e6) | 0.625 | 1.72 |
| sum (1e6) | 0.107 | 0.240 |
| sum axis=0 (1000x1000) | 0.087 | 0.103 |
| sum axis=1 (1000x1000) | 0.104 | 0.226 |
| mean+std (1e6) | 0.700 | 2.28 |
| max (1e6) | 0.128 | 0.076 |
| argmax (1e6) | 0.201 | 0.112 |
| int sum (1e6) | 0.132 | 0.134 |
| cumsum (1e6) | 0.834 | 3.75 |
| m + row (1000x1000) | 0.188 | 1.16 |
| m.T copy (1000x1000) | 0.824 | 1.59 |
| m[:, ::2] * 2 | 0.348 | 0.618 |
| a[idx] (1e6) | 1.72 | 1.37 |
| sort (1e6) | 22.2 | 9.66 |
| sort int (1e6) | 13.3 | 5.14 |
| argsort (1e6) | 27.4 | 21.5 |
| unique int (1e6) | 12.8 | 8.78 |
| median (1e6) | 7.85 | 8.46 |
| rng.random 1e6 | 2.58 | 2.71 |
| rng.normal 1e6 | 9.86 | 11.9 |
| 1000 x a+b (3) | 0.025 | 0.496 |
| 1000 x (a*2+b)/3 .sum() (10) | 0.027 | 2.57 |
| 1000 x dot (3) | 0.0057 | 0.422 |
| 1000 x 3x3 @ 3 | 0.038 | 0.889 |
| 1000 x a[i] | 0.0016 | 0.081 |
| 1000 x a[i] = v | 0.0009 | 0.053 |

</details>

## NumPy: linear algebra, FFT, random numbers

The same text; NumPy 2.5.4 with OpenBLAS on one thread. Programs: [`bench/python/numpy_linalg.py`](python/numpy_linalg.py).

| Rival | ratio | rows won |
|---|---|---|
| NumPy | 0.99 | 10 of 18 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | NumPy |
|---|---:|---:|
| matmul 32 | 0.0012 | 0.0023 |
| matmul 100 | 0.038 | 0.034 |
| matmul 500 | 4.31 | 5.12 |
| matmul 1500 | 125 | 133 |
| matvec 500 | 0.046 | 0.021 |
| dot 1e6 | 0.206 | 0.150 |
| solve 100 | 0.057 | 0.053 |
| solve 500 | 2.48 | 2.77 |
| solve 1500 | 59.9 | 58.0 |
| inv 100 | 0.129 | 0.172 |
| inv 500 | 7.90 | 11.4 |
| cholesky 500 | 7.88 | 5.34 |
| eigh 200 | 5.48 | 2.53 |
| svd 200 | 11.1 | 4.58 |
| qr 200 | 1.03 | 1.18 |
| eig 100 | 3.00 | 3.64 |
| fft 2**16 | 0.369 | 1.16 |
| fft 1000 | 0.010 | 0.012 |

</details>

## Matrix products on one core: OpenBLAS

`np.matmul` of Cypra's library against the OpenBLAS that comes with NumPy, called from C. The library is written in Cypra, but the innermost part of the matrix product is C of our own (`runtime/blas.c`, `runtime/gemm.h`). `three loops` is the product as anybody writes it, in Cypra: the compiler recognises it and calls the same code.

| Rival | ratio | rows won |
|---|---|---|
| OpenBLAS | 1.08 | 21 of 26 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | three loops | OpenBLAS |
|---|---:|---:|---:|
| f64, 1 thread: 8 x 8 | 3.72e-05 | – | 3.79e-05 |
| f64, 1 thread: 10 x 10 | 7.90e-05 | – | 8.20e-05 |
| f64, 1 thread: 16 x 16 | 0.00016 | – | 0.00018 |
| f64, 1 thread: 30 x 30 | 0.00097 | – | 0.001 |
| f64, 1 thread: 64 x 64 | 0.009 | – | 0.0089 |
| f64, 1 thread: 100 x 100 | 0.038 | – | 0.034 |
| f64, 1 thread: 128 x 128 | 0.074 | – | 0.088 |
| f64, 1 thread: 250 x 250 | 0.593 | – | 0.614 |
| f64, 1 thread: 256 x 256 | 0.616 | – | 0.684 |
| f64, 1 thread: 500 x 500 | 4.48 | – | 4.79 |
| f64, 1 thread: 512 x 512 | 4.66 | – | 4.95 |
| f64, 1 thread: 1000 x 1000 | 36.7 | – | 36.2 |
| f64, 1 thread: 1024 x 1024 | 37.3 | – | 42.2 |
| f32, 1 thread: 8 x 8 | 2.77e-05 | – | 5.26e-05 |
| f32, 1 thread: 10 x 10 | 5.10e-05 | – | 6.95e-05 |
| f32, 1 thread: 16 x 16 | 8.54e-05 | – | 0.0001 |
| f32, 1 thread: 30 x 30 | 0.00049 | – | 0.00056 |
| f32, 1 thread: 64 x 64 | 0.0043 | – | 0.0046 |
| f32, 1 thread: 100 x 100 | 0.018 | – | 0.017 |
| f32, 1 thread: 128 x 128 | 0.038 | – | 0.041 |
| f32, 1 thread: 250 x 250 | 0.272 | – | 0.278 |
| f32, 1 thread: 256 x 256 | 0.296 | – | 0.300 |
| f32, 1 thread: 500 x 500 | 2.15 | – | 2.14 |
| f32, 1 thread: 512 x 512 | 2.30 | – | 2.30 |
| f32, 1 thread: 1000 x 1000 | 17.1 | – | 17.6 |
| f32, 1 thread: 1024 x 1024 | 18.8 | – | 19.3 |

</details>

## Matrix products on 24 threads: OpenBLAS

As before. OpenBLAS uses fewer threads for small matrices by its own choice.

| Rival | ratio | rows won |
|---|---|---|
| OpenBLAS | 1.94 | 16 of 16 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | three loops | OpenBLAS |
|---|---:|---:|---:|
| f64, 24 threads: 100 x 100 | 0.022 | – | 0.033 |
| f64, 24 threads: 128 x 128 | 0.032 | – | 0.111 |
| f64, 24 threads: 250 x 250 | 0.160 | – | 0.386 |
| f64, 24 threads: 256 x 256 | 0.185 | – | 0.396 |
| f64, 24 threads: 500 x 500 | 0.938 | – | 1.66 |
| f64, 24 threads: 512 x 512 | 1.20 | – | 1.84 |
| f64, 24 threads: 1000 x 1000 | 7.66 | – | 11.3 |
| f64, 24 threads: 1024 x 1024 | 8.40 | – | 12.1 |
| f32, 24 threads: 100 x 100 | 0.015 | – | 0.017 |
| f32, 24 threads: 128 x 128 | 0.021 | – | 0.068 |
| f32, 24 threads: 250 x 250 | 0.091 | – | 0.352 |
| f32, 24 threads: 256 x 256 | 0.093 | – | 0.325 |
| f32, 24 threads: 500 x 500 | 0.521 | – | 0.915 |
| f32, 24 threads: 512 x 512 | 0.610 | – | 0.953 |
| f32, 24 threads: 1000 x 1000 | 3.74 | – | 5.39 |
| f32, 24 threads: 1024 x 1024 | 4.12 | – | 5.76 |

</details>

## Six loops of numbers: C++ and OpenMP

Plain loops. C++ with `-O3 -march=native`, on all cores with OpenMP. Cypra shares them over the cores with `parallel for`. Programs: [`bench/gpu/`](gpu/).

| Rival | ratio | rows won |
|---|---|---|
| C++ | 1.86 | 3 of 6 |
| C++ with OpenMP | 1.91 | 3 of 6 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | C++ | C++ with OpenMP |
|---|---:|---:|---:|
| one core: mandelbrot | 1,124 | 1,034 | – |
| one core: nbody | 87.6 | 399 | – |
| one core: product | 41.9 | 40.1 | – |
| one core: blur | 12.8 | 12.1 | – |
| one core: life | 6.79 | 20.8 | – |
| one core: particles | 1.72 | 6.18 | – |
| all cores: mandelbrot | 92.4 | – | 85.8 |
| all cores: nbody | 15.9 | – | 51.1 |
| all cores: product | 8.98 | – | 8.59 |
| all cores: blur | 3.54 | – | 3.50 |
| all cores: life | 1.11 | – | 4.78 |
| all cores: particles | 0.314 | – | 1.25 |

</details>

## The standard library: CPython

The same text. CPython's `json`, `re`, `csv` and `hashlib` are written in C. Cypra's are written in Cypra, except for a few inner loops in C: the fast engine of `re`, the digits of `BigInt` and Base64 with vectors. Programs: [`bench/python/stdlib.py`](python/stdlib.py).

| Rival | ratio | rows won |
|---|---|---|
| CPython | 6.84 | 15 of 17 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | CPython |
|---|---:|---:|
| json.dumps | 4.81 | 22.8 |
| json.loads | 8.04 | 33.7 |
| re.findall | 3.47 | 22.0 |
| re.sub | 2.32 | 23.8 |
| csv | 9.04 | 47.8 |
| split + upper + join | 83.2 | 443 |
| Counter | 2.56 | 21.2 |
| defaultdict | 2.56 | 14.7 |
| heapq | 24.1 | 145 |
| deque | 2.04 | 55.6 |
| bisect | 22.0 | 106 |
| sha256 | 2.59 | 2.09 |
| md5 | 5.70 | 4.70 |
| base64 | – | 15.4 |
| datetime | 26.9 | 217 |
| random | 4.65 | 226 |
| statistics | 1.18 | 57.7 |
| textwrap | 2.89 | 25.9 |

</details>

## json and csv: CPython

The same text. Programs: [`bench/python/json_csv.py`](python/json_csv.py).

| Rival | ratio | rows won |
|---|---|---|
| CPython | 5.39 | 8 of 8 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | CPython |
|---|---:|---:|
| json_read_big | 0.738 | 2.37 |
| json_write_big | 0.541 | 2.73 |
| json_write_indent | 0.679 | 13.9 |
| json_read_5000_small | 1.22 | 7.47 |
| json_write_5000_small | 1.08 | 8.26 |
| json_write_escapes | 0.015 | 0.015 |
| csv_read | 0.559 | 3.30 |
| csv_write | 0.427 | 3.30 |

</details>

## A chess engine: C++

The same engine twice, written for this project: the same positions are searched, but the code is not the same line by line.

| Rival | ratio | rows won |
|---|---|---|
| C++ | 0.83 | 0 of 1 |
| C++, for this processor | 0.83 | 0 of 1 |

<details><summary>All rows (ms, less is better)</summary>

| | Cypra | C++ | C++, for this processor |
|---|---:|---:|---:|
| search to depth 11: a million positions | 505 | 419 | 421 |

</details>

## Graphics cards: CUDA C++

The loops of [`bench/gpu`](gpu/) with `@gpu parallel for`, plain Cypra without a word about blocks or shared memory, against CUDA C++. For each row there are up to four CUDA programs: plain, with the usual improvements, tuned to the limit of what we could do, and the libraries of NVIDIA (cuBLAS, cuSPARSE, Thrust, CUB); the quickest of them counts. Measured on Google Colab on 26 December 2026 with the released version, five rounds, one second of rest before every row; both sides give the same results. The 180 tests of the library for the card passed on the T4. The tables show the time in the middle, which the card keeps up; the quickest times are nearer to one another: there the ratio is 1.48 on the T4 and 1.26 on the L4, and 7 of 11 rows are won on both. The numbers say nothing about other cards.

### Tesla T4

Ratio 1.54, 10 of 11 rows won. Without `mandelbrot`, `life` and `particles`, which win through ways that a CUDA programmer could write by hand, too, the ratio is 1.15.

| ms, middle time | Cypra | best CUDA | ratio |
|---|---:|---:|---:|
| mandelbrot | 0.422 | 1.133 | 2.68 |
| nbody | 1.746 | 1.826 | 1.05 |
| product | 0.436 | 0.518 | 1.19 |
| blur | 0.670 | 0.941 | 1.40 |
| life | 0.039 | 0.137 | 3.51 |
| particles | 0.032 | 0.131 | 4.09 |
| sum | 0.258 | 0.271 | 1.05 |
| running_sum | 0.627 | 0.570 | 0.91 |
| histogram | 0.267 | 0.310 | 1.16 |
| sparse | 1.098 | 1.537 | 1.40 |
| library_product | 0.451 | 0.503 | 1.12 |

### L4

Ratio 1.28, 7 of 11 rows won. Without `life` the ratio is 1.18.

| ms, middle time | Cypra | best CUDA | ratio |
|---|---:|---:|---:|
| mandelbrot | 0.191 | 0.551 | 2.88 |
| nbody | 1.144 | 0.966 | 0.84 |
| product | 0.176 | 0.191 | 1.09 |
| blur | 0.579 | 0.578 | 1.00 |
| life | 0.017 | 0.051 | 3.00 |
| particles | 0.013 | 0.022 | 1.69 |
| sum | 0.275 | 0.279 | 1.01 |
| running_sum | 0.589 | 0.580 | 0.98 |
| histogram | 0.269 | 0.266 | 0.99 |
| sparse | 0.590 | 0.657 | 1.11 |
| library_product | 0.185 | 0.189 | 1.02 |

## Memory

The most memory that a program used, rival divided by Cypra: above 1, Cypra needs less. All programs of the comparisons with other languages where the whole program is measured, Cypra as written. Cypra has a garbage collector.

| Rival | ratio | rows where Cypra needs less |
|---|---:|---:|
| Goose | 0.64 | 1 of 32 |
| Goose, clang | 0.67 | 2 of 32 |
| C++ | 0.89 | 27 of 76 |
| C++ expert | 0.62 | 21 of 86 |
| Rust | 0.81 | 15 of 83 |
| Codon | 2.89 | 10 of 12 |
| C | 0.86 | 2 of 14 |
| Go | 1.21 | 6 of 7 |
| Java | 5.12 | 7 of 7 |
| Node | 4.47 | 7 of 7 |
| CPython | 2.60 | 7 of 7 |

## Python programs

Cypra runs `.py` files, too, but it is not Python. Of 10,075 examples in the documentation of 926 files of [TheAlgorithms/Python](https://github.com/TheAlgorithms/Python), 7,981 (79.2 %) give exactly CPython's output. 206 give another value (185 of them differ only by `.0`). The others are refused by the compiler, alone or with their whole file, or were not reached because an earlier example of the same file stopped the program.
