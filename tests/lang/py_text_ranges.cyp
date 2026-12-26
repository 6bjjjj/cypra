# startswith and endswith with a range look only at that part, also near the end of a long text
import time
s = "let abc = 0x1F + 12.5; # a comment\n" * 100000
n = len(s)
t = time.perf_counter()
h = 0
for i in range(n - 60000, n):
    if s.startswith("0x", i): h = (h * 31 + i) % 1000003
    if s.endswith(";", 5, i): h = (h * 33 + i) % 1000003
print(h, time.perf_counter() - t < 1.5)
w = "añb語c"
for a in (-9, -5, -1, 0, 1, 2, 4, 5, 7):
    print([w.startswith(p, a) for p in ("", "a", "ñb", "語", "c", "cc")], [w.endswith(p, a) for p in ("", "c", "語c", "añb語c", "xañb語c")],
          [w.startswith(p, a, 3) for p in ("", "ñb", "b語")], [w.endswith(p, 1, a) for p in ("", "b", "añ")])
