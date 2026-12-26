import binascii, sys
def attempt(f) -> str:
    try: return f()
    except binascii.Error as e: return f"Error {e}"
    except ValueError as e: return f"ValueError {e}"
    except OverflowError as e: return f"OverflowError {e}"
for line in open(sys.argv[1], encoding="utf-8"):
    f = line.rstrip("\n").split("\t")
    if f[0] == "H":
        d, n = bytes.fromhex(f[1]), int(f[3])
        print(attempt(lambda: d.hex(f[2], n)), attempt(lambda: d.hex(f[2])), d.hex(), attempt(lambda: binascii.hexlify(d, f[2], n).decode("latin-1")), attempt(lambda: d.hex(b":", n)), attempt(lambda: binascii.hexlify(d, b"\xe9", n).decode("latin-1")), sep="|")
    else: print(attempt(lambda: bytes.fromhex(f[1]).hex()), attempt(lambda: bytearray.fromhex(f[1]).hex()), attempt(lambda: binascii.unhexlify(f[1]).hex()), sep="|")
