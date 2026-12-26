import csv, io, sys
def low(s: str) -> str: return "'" + "".join([c if 32 <= ord(c) < 127 else f"<{ord(c)}>" for c in s]) + "'"
def text(h: str) -> str: return "" if h == "-" else bytes.fromhex(h).decode()
for line in open(sys.argv[1]):
    f = line.rstrip("\n").split("\t")
    d, q, e = text(f[1]), text(f[2]), text(f[3])
    double, skip, quoting, strict = text(f[4]) == "1", text(f[5]) == "1", int(text(f[6])), text(f[7]) == "1"
    out: list[str] = []
    try:
        if f[0] == "R":
            s = text(f[8])
            if f[9] == "1":
                if e and q: r = csv.reader(s.splitlines(keepends=True), delimiter=d, quotechar=q, escapechar=e, doublequote=double, skipinitialspace=skip, quoting=quoting, strict=strict)
                elif q: r = csv.reader(s.splitlines(keepends=True), delimiter=d, quotechar=q, doublequote=double, skipinitialspace=skip, quoting=quoting, strict=strict)
                else: r = csv.reader(s.splitlines(keepends=True), delimiter=d, doublequote=double, skipinitialspace=skip, quoting=csv.QUOTE_NONE, strict=strict)
            elif e and q: r = csv.reader(io.StringIO(s, newline=""), delimiter=d, quotechar=q, escapechar=e, doublequote=double, skipinitialspace=skip, quoting=quoting, strict=strict)
            elif q: r = csv.reader(io.StringIO(s, newline=""), delimiter=d, quotechar=q, doublequote=double, skipinitialspace=skip, quoting=quoting, strict=strict)
            else: r = csv.reader(io.StringIO(s, newline=""), delimiter=d, doublequote=double, skipinitialspace=skip, quoting=csv.QUOTE_NONE, strict=strict)
            for row in r: out.append("[" + " ".join([low(str(x)) for x in row]) + "]")
        else:
            g = io.StringIO()
            end = text(f[9])
            if e and q: w = csv.writer(g, delimiter=d, quotechar=q, escapechar=e, doublequote=double, quoting=quoting, lineterminator=end)
            elif q: w = csv.writer(g, delimiter=d, quotechar=q, doublequote=double, quoting=quoting, lineterminator=end)
            else: w = csv.writer(g, delimiter=d, doublequote=double, quoting=csv.QUOTE_NONE, lineterminator=end)
            try:
                for row in f[8].split(";"):
                    if row: w.writerow([] if row == "!" else [text(x) for x in row.split(",")])
            except csv.Error as x: out.append(f"Error {x}")
            out.append(low(g.getvalue()))
    except csv.Error as x: out.append(f"Error {x}")
    except TypeError as x: out.append(f"TypeError {x}")
    except ValueError as x: out.append(f"ValueError {x}")
    print(" ".join(out))
