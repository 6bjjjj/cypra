# Texts of a program that look like the marks and words that the steps of cgen look for in the C code. at_level() in wide.rs replaces two of them in a whole function, texts and all.

def scale(xs: list[float], ys: list[float], k: float) -> str:
    for i in range(len(xs)):
        ys[i] = xs[i] * k + 1.0
    return f"BG_WIDE_VECTORS and BG_SCAN_BYTES: {ys[0]}"

def scale_and_print(xs: list[float], ys: list[float], k: float) -> None:
    for i in range(len(xs)):
        ys[i] = xs[i] * k - 1.0
    print(f"BG_WIDE_VECTORS={ys[-1]} BG_SCAN_BYTES={len(ys)} CY_V3 cy_cpu >= 3 ?")

def known(name: str, xs: list[float], ys: list[float]) -> int:
    for i in range(len(xs)):
        ys[i] = xs[i] + ys[i]
    if name == "BG_WIDE_VECTORS!": return 1
    if name == "the BG_SCAN_BYTES of a loop": return 2
    return 0

def marks(xs: list[int], n: int) -> str:
    s = 0
    for x in xs: s += x * n
    a = f"//@5 //long+ //long: //aside h5 \x01{s}\x02\x03S\n//@7\n//long 1\n//long:\n{n}"
    b = f"goto X5; to5_x:; }} {{ (\" ' /* {s} */ CY_TRY( setjmp &&Y #define\n#include {n}"
    return a + b

def step(code: list[int]) -> list[str]:
    out: list[str] = []
    pc = 0
    while pc < len(code):
        c = code[pc]
        if c == 1: out.append(f"\x03S//@1 {pc}")
        elif c == 2: out.append(f"\x03K(x == 2) \x03N {pc}")
        elif c == 3: out.append(f"to_x:; goto M5; }} else {{ {pc}")
        elif c == 4: out.append(f"continue; break; return; {pc} \x01 \x02")
        elif c == 5: out.append(f"//long {pc}\n//long:\n")
        else: out.append("\x03E")
        pc += 1
    return out

for n in (1, 40, 5000):
    xs = [float(i % 50) for i in range(n)]
    ys = [0.0] * n
    print(scale(xs, ys, 2.0))
    scale_and_print(xs, ys, 3.0)
    print(known("BG_WIDE_VECTORS!", xs, ys), known("the BG_SCAN_BYTES of a loop", xs, ys), known("1!", xs, ys), ys[-1])
print(repr(marks([1, 2, 3], 4)))
print(step([1, 2, 3, 4, 5, 6, 0, 1]))
