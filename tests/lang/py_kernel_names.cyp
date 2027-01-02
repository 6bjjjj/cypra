# The driver looks for the names of kernels and of shared loops in the whole C text (driver.rs compile: uses_blas, uses_cores), the generator only in the functions (cgen/mod.rs program).
# A constant text of the program that has such a word stands among the data: then the runtime is built for threads (CY_MT), and the program is not.

NOTES = ["see cy_sums_f64 and cy_gemm_f32", "a loop with cy_loop_share", "the struct CyPart of a loop"]

def longest(xs: list[str]) -> str:
    best = ""
    for x in xs:
        if len(x) > len(best): best = x
    return best

rows: list[list[int]] = []
for i in range(2000): rows.append([i, i * i, len(NOTES[i % 3])])
print(longest(NOTES), sum(r[1] + r[2] for r in rows))
for n in NOTES: print(n, n.count("cy_"))
