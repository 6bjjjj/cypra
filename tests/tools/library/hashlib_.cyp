import hashlib, sys, zlib
def feed(h, d: bytes, steps: str) -> str:
    i = 0
    out = ""
    for s in steps.split(","):
        if s:
            h.update(d[i:i + int(s)])
            i += int(s)
            if int(s) % 7 == 3:         # a copy goes its own way
                g = h.copy()
                g.update(b"other")
                out += (g.hexdigest(20) if h.name.startswith("shake") else g.hexdigest())[:8] + " "
    h.update(d[i:])
    return out
def one(f: list[str]) -> str:
    if f[0] == "H":
        d = bytes.fromhex(f[2])
        h = hashlib.new(f[1])
        r = feed(h, d, f[3])
        return f"{r}{h.hexdigest()} {h.digest().hex() == h.hexdigest()} {hashlib.new(f[1], d).hexdigest() == h.hexdigest()} {h.name} {h.digest_size} {h.block_size}"
    if f[0] == "S":
        d = bytes.fromhex(f[2])
        h = hashlib.shake_128() if f[1] == "shake_128" else hashlib.shake_256()
        r = feed(h, d, f[3])
        return f"{r}{h.hexdigest(int(f[4])) if int(f[4]) >= 0 else ''} {h.name} {h.digest_size} {h.block_size}"
    if f[0] == "B" or f[0] == "b":
        d, key, salt, person = bytes.fromhex(f[1]), bytes.fromhex(f[4]), bytes.fromhex(f[5]), bytes.fromhex(f[6])
        if f[0] == "B": h = hashlib.blake2b(digest_size=int(f[3]), key=key, salt=salt, person=person, fanout=int(f[7]), depth=int(f[8]), leaf_size=int(f[9]), node_offset=int(f[10]), node_depth=int(f[11]), inner_size=int(f[12]), last_node=f[13] == "1")
        else: h = hashlib.blake2s(digest_size=int(f[3]), key=key, salt=salt, person=person, fanout=int(f[7]), depth=int(f[8]), leaf_size=int(f[9]), node_offset=int(f[10]), node_depth=int(f[11]), inner_size=int(f[12]), last_node=f[13] == "1")
        r = feed(h, d, f[2])
        return f"{r}{h.hexdigest()} {h.name} {h.digest_size} {h.block_size}"
    if f[0] == "P":
        if f[5]: return hashlib.pbkdf2_hmac(f[1], bytes.fromhex(f[2]), bytes.fromhex(f[3]), int(f[4]), int(f[5])).hex()
        return hashlib.pbkdf2_hmac(f[1], bytes.fromhex(f[2]), bytes.fromhex(f[3]), int(f[4])).hex()
    if f[0] == "N":
        h = hashlib.new(f[1], bytes.fromhex(f[2]))
        return f"{h.name} {h.hexdigest(16) if h.name.startswith('shake') else h.hexdigest()}"
    d = bytes.fromhex(f[1])
    c, a, i = zlib.crc32(d, int(f[2])), zlib.adler32(d, int(f[2])), 0
    p, q = 0, 1
    for s in f[3].split(","):
        if s:
            p, q = zlib.crc32(d[i:i + int(s)], p), zlib.adler32(d[i:i + int(s)], q)
            i += int(s)
    return f"{c} {a} {zlib.crc32(d[i:], p) == zlib.crc32(d)} {zlib.adler32(d[i:], q) == zlib.adler32(d)}"
for line in open(sys.argv[1]):
    f = line.rstrip("\n").split("\t")
    try: r = one(f)
    except ValueError as e: r = "ValueError" if f[0] == "P" else f"ValueError {e}"
    except OverflowError as e: r = f"OverflowError {e}"
    print(r)
