# Files of text with every newline=, in pieces of every size, at the borders of the buffer (8192 and 65536 bytes), in three encodings
ENDS = ["None", "", "\n", "\r", "\r\n"]
def text(R, ascii):
    n = R.choice([0, 1, 2, 3, 5, 8, 20]); parts = ["\r", "\n", "\r\n", "a", "bc", " ", "\n\r", "\r\r\n"] + ([] if ascii else ["é", "ß"]) + (["x" * R.choice([8190, 8191, 8192, 65534, 65535, 65536])] if R.random() < .05 else [])
    return "".join(R.choice(parts) for _ in range(n))
def cases(R, n):
    for _ in range(n):
        enc = R.choice(["utf-8", "utf-8", "utf-8", "latin-1", "cp1252"]); e = R.choice(ENDS); k = R.choice("RRRRWWSGU")
        s = text(R, False).encode(enc).hex() or "-"
        ops = ",".join(R.choice(["r1", "r2", "r3", "r7", "r0", "l", "l", "l", "L", "a", "t", "s", "i", "z"] if k in "RU" and enc == "utf-8" else ["r1", "r2", "r9", "l", "l", "L", "a", "i"]) for _ in range(R.randint(1, 6)))
        yield f"{k}\t{enc}\t{ENDS.index(e)}\t{s}\t{ops}\t{text(R, False).encode(enc).hex() or '-'}"
def known(case, x, y): pass
