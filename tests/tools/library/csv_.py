PARTS = ["a", "bc", '"', '""', ",", ",", "\n", "\r\n", "\r", " ", "é", "😀", "long field without anything in it", "0.5", "-3", ";", "'", "\t", "\\", "\\\\", '"x"', '"a,b"', '"line\nbreak"', "'q;r'", " \"s\"", "1e5", "nan"]
def soup(R, n): return "".join(R.choice(PARTS) for _ in range(R.randint(0, n)))
def cases(R, n):
    for _ in range(n):
        d = [R.choice([",", ",", ";", "\t", "|", " ", "a"]), R.choice(['"', '"', "'", "|", ""]), R.choice(["", "", "\\", "b", "\""]), str(R.randint(0, 3) and 1), str(R.randint(0, 1)), str(R.randint(0, 3)), str(R.randint(0, 1))]
        if R.random() < .55:
            if d[5] == "2": d[5] = "0"          # (reading with QUOTE_NONNUMERIC makes numbers of fields)
            yield "\t".join(["R", *[x.encode().hex() for x in d], soup(R, R.choice([4, 10, 30])).encode().hex(), str(R.randint(0, 1))])
        else: yield "\t".join(["W", *[x.encode().hex() for x in d], ";".join(",".join((soup(R, 3) + "\x01" * 0).encode().hex() or "-" for _ in range(R.randint(0, 4))) or "!" for _ in range(R.randint(0, 4))), R.choice(["0d0a", "0a", "2121", "3b"])])
