import struct, sys
def one(f: list[str]) -> str:
    if f[0] == "S": return str(struct.calcsize(f[1]))
    if f[0] == "P": return struct.pack(f[1], int(f[2])).hex()
    if f[0] == "F": return struct.pack(f[1], float(f[2])).hex()
    b = bytes.fromhex(f[2])
    match f[1]:
        case "<bBhHiIlLqQ": return repr(struct.unpack("<bBhHiIlLqQ", b))
        case ">bBhHiIlLqQ": return repr(struct.unpack(">bBhHiIlLqQ", b))
        case "=iq": return repr(struct.unpack("=iq", b))
        case "bi": return repr(struct.unpack("bi", b))
        case "@bhiq": return repr(struct.unpack("@bhiq", b))
        case "<3s2xh": return repr(struct.unpack("<3s2xh", b))
        case "10sB": return repr(struct.unpack("10sB", b))
        case "?c": return repr(struct.unpack("?c", b))
        case "<efd": return repr(struct.unpack("<efd", b))
        case ">efd": return repr(struct.unpack(">efd", b))
        case "5p": return repr(struct.unpack("5p", b))
        case "<0i": return repr(struct.unpack("<0i", b))
        case "iii": return repr(struct.unpack("iii", b))
        case "2h3B": return repr(struct.unpack("2h3B", b))
        case "cy": return repr(struct.unpack("cy", b))
        case "qb": return repr(struct.unpack("qb", b))
        case "!HI": return repr(struct.unpack("!HI", b))
        case "<2q": return repr(struct.unpack("<2q", b))
        case "s": return repr(struct.unpack("s", b))
        case "0s": return repr(struct.unpack("0s", b))
        case "3x": return repr(struct.unpack("3x", b))
        case "<d": return repr(struct.unpack("<d", b))
        case "<f": return repr(struct.unpack("<f", b))
        case "cx?": return repr(struct.unpack("cx?", b))
        case _: return "?"
for line in open(sys.argv[1], encoding="utf-8"):
    f = line.rstrip("\n").split("\t")
    try: r = one(f)
    except struct.error as e: r = f"error {e}"
    except OverflowError as e: r = f"OverflowError {e}"
    except ValueError as e: r = f"ValueError {e}"
    print(r)
