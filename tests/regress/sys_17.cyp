# '@inline' is accepted and does nothing (cgen/mod.rs looks at "noinline" only). gcc does not inline helpers with many call
# sites, such as the 64 calls of _r256 in std/hashlib: sha256 runs at 134 MB/s; with always_inline added by hand to the
# generated C it ran at 176-205 MB/s, the speed of a plain C version on the same machine.
# expected: "__attribute__((always_inline))" in the output of 'cypra run --emit-c bug_17.cyp'    happens: plain "static i64 fn..."
@inline
def f(x: int) -> int: return x * 3 + 1
print(f(1), f(2))
