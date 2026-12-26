import base64, binascii, sys
def enc(k: str, d: bytes, flag: bool, wrap: int) -> bytes:
    match k:
        case "b64": return base64.b64encode(d, b"-!") if flag else base64.b64encode(d)
        case "url": return base64.urlsafe_b64encode(d)
        case "b32": return base64.b32encode(d)
        case "hex32": return base64.b32hexencode(d)
        case "b85": return base64.b85encode(d, pad=flag)
        case "a85": return base64.a85encode(d, foldspaces=flag, wrapcol=wrap, pad=wrap == 5, adobe=wrap == 20)
        case "b16": return base64.b16encode(d)
        case _: return base64.encodebytes(d)
def dec(k: str, d: bytes, a: bool, b: bool) -> bytes:
    match k:
        case "b64": return base64.b64decode(d, validate=a)
        case "url": return base64.urlsafe_b64decode(d)
        case "b32": return base64.b32decode(d, casefold=a)
        case "hex32": return base64.b32hexdecode(d, casefold=a)
        case "b85": return base64.b85decode(d)
        case "a85": return base64.a85decode(d, foldspaces=a, adobe=b)
        case "b16": return base64.b16decode(d, casefold=a)
        case _: return base64.decodebytes(d)
def attempt(f) -> str:
    try: return f()
    except binascii.Error as e: return f"Error {e}"
    except ValueError as e: return f"ValueError {e}"
for line in open(sys.argv[1]):
    f = line.rstrip("\n").split("\t")
    d, a, b = bytes.fromhex(f[2]), f[3] == "1", int(f[4])
    if f[0] == "E": print(attempt(lambda: enc(f[1], d, a, b).decode("latin-1").replace("\n", "|")))
    else: print(attempt(lambda: dec(f[1], d, a, b == 1).hex()), attempt(lambda: binascii.a2b_base64(d, strict_mode=a).hex()) if f[1] in ["b64", "mime"] else "", sep=" ")
