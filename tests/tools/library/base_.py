import base64, binascii
def data(R): return R.choice([R.randbytes(R.choice([0, 1, 2, 3, 4, 5, R.randint(0, 40), R.randint(0, 200)])), bytes(R.randint(0, 9)), bytes([R.choice([0, 255, 32, 46])]) * R.randint(0, 40)])
KINDS = ["b64", "url", "b32", "hex32", "b85", "a85", "b16", "mime"]
def cases(R, n):
    for _ in range(n):
        d = data(R); k = R.choice(KINDS)
        if R.random() < .35: yield f"E\t{k}\t{d.hex()}\t{R.randint(0, 1)}\t{R.choice([0, 0, 1, 5, 20])}"; continue
        e = {"b64": base64.b64encode, "url": base64.urlsafe_b64encode, "b32": base64.b32encode, "hex32": base64.b32hexencode, "b16": base64.b16encode, "b85": base64.b85encode, "a85": base64.a85encode, "mime": base64.encodebytes}[k](d)
        e = bytearray(e)
        for _ in range(R.choice([0, 0, 1, 1, 2, 3])):
            i = R.randint(0, len(e)); q = R.randint(0, 5)
            if q == 0: e = e[:i]
            elif q == 1: e[i:i] = R.choice([b"=", b"==", b" ", b"\n", b"\r\n", b"-", b"_", b"!", b"z", b"y", b"~", b"\x00", b"\xe9", b"a", b"A1"])
            elif q == 2 and e: e[min(i, len(e) - 1)] = R.randint(0, 255)
            elif q == 3: e = e[i:]
            elif q == 4: e = bytearray(bytes(e).lower())
            elif q == 5: e = bytearray(bytes(e).rstrip(b"="))
        yield f"D\t{k}\t{bytes(e).hex()}\t{R.randint(0, 1)}\t{R.randint(0, 1)}"
def known(case, x, y):
    if "Excess padding not allowed" in y and case.split("\t")[3] == "1": return "strict: the words of CPython 3.12.10; 3.12.3 lets some of it pass"
