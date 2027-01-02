# Matrix product of numpy.cyp over plain lists. A matrix is a list, the place of its first element and the distances of
# neighbouring rows and columns. out[o + i * od + j] is always stored by rows.

from _np_kernel import *

# out[i] = sum of x[i, k] * y[k] for n rows of m elements
def matrix_vector(z, out, x, p: int, rs: int, cs: int, y, q: int, t: int, n: int, m: int):
    if cs == 1 or rs != 1 or not isinstance(z, (float, f32)):
        if isinstance(z, (float, f32)) and n > 1 and n * m >= PARALLEL_CHEAP:
            parallel for i in range(n): out[i] = dot_row(z, x, p + i * rs, cs, y, q, t, m)
        else:
            for i in range(n): out[i] = dot_row(z, x, p + i * rs, cs, y, q, t, m)
    elif n * m < PARALLEL_CHEAP or m < 128: _add_columns(out, x, p, cs, y, q, t, n, m)
    else:
        # every core adds up some of the columns
        w = min(32, m // 64)
        parts = parallel [_some_columns(x, p + m * k // w * cs, cs, y, q + m * k // w * t, t, n, m * (k + 1) // w - m * k // w) for k in range(w)]
        for part in parts:
            for i in range(n): out[i] = out[i] + part[i]
# out += y[k] * column k of x, for m columns of n elements side by side
def _add_columns[T](out: list[T], x: list[T], p: int, cs: int, y: list[T], q: int, t: int, n: int, m: int):
    for k in range(0, m // 4 * 4, 4):
        v0, v1, v2, v3 = y[q + k * t], y[q + (k + 1) * t], y[q + (k + 2) * t], y[q + (k + 3) * t]
        s0 = p + k * cs
        s1 = s0 + cs
        s2 = s1 + cs
        s3 = s2 + cs
        for i in range(n): out[i] = out[i] + (v0 * x[s0 + i] + v1 * x[s1 + i] + v2 * x[s2 + i] + v3 * x[s3 + i])
    for k in range(m // 4 * 4, m):
        v = y[q + k * t]
        s = p + k * cs
        for i in range(n): out[i] = out[i] + v * x[s + i]
def _some_columns[T](x: list[T], p: int, cs: int, y: list[T], q: int, t: int, n: int, m: int) -> list[T]:
    out = [T(0)] * n
    _add_columns(out, x, p, cs, y, q, t, n, m)
    return out

# The kernel for matrix products (runtime/blas.c) uses the caches, the widest vectors of the processor and, for large products, all cores.
# Loops written out would call it, too, but without fused operations, because their results are defined to the last bit.
extern "cypra.h" def cy_gemm_lists_f64(x: ptr, xn: int, x0: int, xr: int, a: ptr, an: int, a0: int, ar: int, ak: int, y: ptr, yn: int, y0: int, yk: int, rows: int, inner: int, cols: int) threadsafe changes x
extern "cypra.h" def cy_gemm_lists_f32(x: ptr, xn: int, x0: int, xr: int, a: ptr, an: int, a0: int, ar: int, ak: int, y: ptr, yn: int, y0: int, yk: int, rows: int, inner: int, cols: int) threadsafe changes x
# out += x @ y, all three by rows; out must not overlap the others
def _add_plain[T](out: list[T], o: int, od: int, x: list[T], p: int, rs: int, cs: int, y: list[T], q: int, rt: int, n: int, depth: int, m: int):
    if isinstance(out, list[float]): cy_gemm_lists_f64(out, len(out), o, od, x, len(x), p, rs, cs, y, len(y), q, rt, n, depth, m)
    else: cy_gemm_lists_f32(out, len(out), o, od, x, len(x), p, rs, cs, y, len(y), q, rt, n, depth, m)
def _part_of_product[T](x: list[T], p: int, rs: int, cs: int, y: list[T], q: int, rt: int, n: int, depth: int, m: int) -> list[T]:
    out = [T(0)] * (n * m)
    _add_plain(out, 0, m, x, p, rs, cs, y, q, rt, n, depth, m)
    return out
# out += sign * x @ y; out may be the list of x or y when the places differ
def add_product[T](sign: T, out: list[T], o: int, od: int, x: list[T], p: int, rs: int, cs: int, y: list[T], q: int, rt: int, ct: int, n: int, depth: int, m: int):
    if n <= 0 or depth <= 0 or m <= 0: return
    if ct == 1 and sign == T(1) and not (x is out or y is out): _add_large_or_small(out, o, od, x, p, rs, cs, y, q, rt, n, depth, m)
    else: _add_copies(sign, out, o, od, x, p, rs, cs, y, q, rt, ct, n, depth, m)
def _add_copies[T](sign: T, out: list[T], o: int, od: int, x: list[T], p: int, rs: int, cs: int, y: list[T], q: int, rt: int, ct: int, n: int, depth: int, m: int):
    # the kernel wants the rows of y in one piece, and both apart from the result
    b = [T(0)] * (depth * m)
    for k in range(depth):
        for j in range(m): b[k * m + j] = y[q + k * rt + j * ct]
    if x is out or sign != T(1):
        a = [T(0)] * (n * depth)
        for i in range(n):
            for k in range(depth): a[i * depth + k] = sign * x[p + i * rs + k * cs]
        _add_large_or_small(out, o, od, a, 0, depth, 1, b, 0, m, n, depth, m)
    else: _add_large_or_small(out, o, od, x, p, rs, cs, b, 0, m, n, depth, m)
def _add_large_or_small[T](out: list[T], o: int, od: int, x: list[T], p: int, rs: int, cs: int, y: list[T], q: int, rt: int, n: int, depth: int, m: int):
    if n < 32 and depth >= 768 and n * depth * max(m, 16) >= 2000000: _add_parts(out, o, od, x, p, rs, cs, y, q, rt, n, depth, m)
    else: _add_plain(out, o, od, x, p, rs, cs, y, q, rt, n, depth, m)
def _add_parts[T](out: list[T], o: int, od: int, x: list[T], p: int, rs: int, cs: int, y: list[T], q: int, rt: int, n: int, depth: int, m: int):
    # a small result of long rows and columns: every core adds up a part of their length
    w = min(32, depth // 192)
    parts = parallel [_part_of_product(x, p + depth * k // w * cs, rs, cs, y, q + depth * k // w * rt, rt, n, depth * (k + 1) // w - depth * k // w, m) for k in range(w)]
    for part in parts:
        for i in range(n):
            for j in range(m): out[o + i * od + j] += part[i * m + j]

# A column times a row: every number of the result is one product, and is written once
def _outer(n: int, depth: int, m: int) -> bool: return depth == 1 and n * m < PARALLEL_CHEAP
# The list that matrix_product() gets as `out`: zeros, as it adds to them, except for a column times a row
def product_list(z, n: int, depth: int, m: int):
    if isinstance(z, (float, f32)): return unset(n * m, z) if _outer(n, depth, m) else new(n * m, z)
    else: return new(n * m, z)
# out = x @ y for an out of product_list()
def matrix_product(z, out, o: int, od: int, x, p: int, rs: int, cs: int, y, q: int, rt: int, ct: int, n: int, depth: int, m: int):
    if isinstance(z, (float, f32)):
        if _outer(n, depth, m):
            # each number of a column times a row; 0.0 + x is 0.0 for -0.0, as for longer sums
            for i in range(n):
                v = x[p + i * rs]
                s = o + i * od
                if ct == 1:
                    for j in range(m): out[s + j] = cast(z, 0) + v * y[q + j]
                else:
                    for j in range(m): out[s + j] = cast(z, 0) + v * y[q +% j *% ct]
            return
        if depth <= 48 and n * depth * m >= 300000 and o == 0 and od == m:
            # many short sums: one after another on all cores
            b = [cast(z, 0)][:0]
            for j in range(m):
                for k in range(depth): b.append(y[q + k * rt + j * ct])
            parallel for i in range(n * m): out[i] = dot_row(z, x, p + i // m * rs, cs, b, i % m * depth, 1, depth)
            return
        if n * depth * m > 1500 and m > 3:
            add_product(one_like(z), out, o, od, x, p, rs, cs, y, q, rt, ct, n, depth, m)
            return
        if m <= 3 and depth > 3 and n * depth > 100:
            # few columns: each one is the product of the matrix and a vector
            if o == 0 and od == 1:
                matrix_vector(z, out, x, p, rs, cs, y, q, rt, n, depth)
                return
            column = [cast(z, 0)] * n
            for j in range(m):
                for i in range(n): column[i] = cast(z, 0)
                matrix_vector(z, column, x, p, rs, cs, y, q + j * ct, rt, n, depth)
                for i in range(n): out[o + i * od + j] = column[i]
            return
        for i in range(n):
            for j in range(m):
                v = cast(z, 0)
                a = p +% i *% rs
                b = q +% j *% ct
                for k in range(depth):
                    v += x[a] * y[b]
                    a = a +% cs
                    b = b +% rt
                out[o + i * od + j] = v
    elif isinstance(z, int):
        for i in range(n):
            for k in range(depth):
                v = x[p + i * rs + k * cs]
                s = q + k * rt
                e = o + i * od
                if ct == 1:
                    for j in range(m): out[e + j] = out[e + j] +% v *% y[s + j]
                else:
                    for j in range(m): out[e + j] = out[e + j] +% v *% y[s +% j *% ct]
    else:
        for i in range(n):
            for j in range(m): out[o + i * od + j] = dot_row(z, x, p + i * rs, cs, y, q + j * ct, rt, depth)
