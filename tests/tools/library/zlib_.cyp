import sys, zlib
def numbers(b: bytes) -> str: return f"{len(b)}:{zlib.crc32(b)}"
def one(f: list[str]) -> str:
    if f[0] == "D": return numbers(zlib.decompress(bytes.fromhex(f[2]), int(f[1])))
    if f[0] == "S":
        b = bytes.fromhex(f[2])
        return f"{zlib.crc32(b, int(f[1]))} {zlib.adler32(b, int(f[1]))} {zlib.adler32(b)}"
    if f[0] == "C":
        zdict, d = bytes.fromhex(f[5]), bytes.fromhex(f[6])
        c = zlib.compressobj(int(f[1]), zlib.DEFLATED, int(f[2]), int(f[3]), int(f[4]), zdict) if zdict and int(f[2]) < 16 else zlib.compressobj(int(f[1]), zlib.DEFLATED, int(f[2]), int(f[3]), int(f[4]))
        out: list[str] = []
        i = 0
        for s in f[7].split(","):
            if s:
                n, how = s.split(":")
                out.append(numbers(c.compress(d[i:i + int(n)])))
                if how != "0": out.append(numbers(c.flush(int(how))))
                i += int(n)
        return " ".join(out) + " " + numbers(c.compress(d[i:])) + " " + numbers(c.flush())
    return pieces(f)
# in pieces, with a limit for the output: what the object gives out and knows after every step
def pieces(f: list[str]) -> str:
    zdict, z = bytes.fromhex(f[2]), bytes.fromhex(f[3])
    u = zlib.decompressobj(int(f[1]), zdict) if zdict else zlib.decompressobj(int(f[1]))
    out: list[str] = []
    i = 0
    whole = 0
    n = 0
    try:
        for s in f[4].split(","):
            if not s: break
            a, b = s.split(":")
            if f[5] == "3":     # goes on, whatever happens
                try: u.decompress(z[i:i + int(a)], int(b))
                except zlib.error as e: out.append(f"error {e}")
                i += int(a)
                continue
            r = u.decompress(z[i:i + int(a)], int(b))
            whole = zlib.crc32(r, whole)
            n += len(r)
            i += int(a)
            rounds = 0
            while u.unconsumed_tail and not u.eof and rounds < 60:
                r = u.decompress(u.unconsumed_tail, int(b))
                whole = zlib.crc32(r, whole)
                n += len(r)
                rounds += 1
            if len(out) < 40: out.append(f"{n} {whole} {u.eof} {len(u.unused_data)} {len(u.unconsumed_tail)}")
            if f[5] == "1" and i > len(z) // 2 and not u.eof: u = u.copy()
        if f[5] != "2":
            r = u.flush()
            out.append(f"flush {len(r)} {zlib.crc32(r)} {u.eof} {len(u.unused_data)} {len(u.unconsumed_tail)}")
    except zlib.error as e: out.append(f"error {e}")
    return ", ".join(out)
for line in open(sys.argv[1]):
    f = line.rstrip("\n").split("\t")
    try: r = one(f)
    except zlib.error as e: r = f"zlib.error {e}"
    except ValueError as e: r = f"ValueError {e}"
    except OverflowError as e: r = "OverflowError"
    print(r)
