# Methods that belong to the type, called through a value: the value itself is no argument
s, d, b, n, x = "GCTA", {"a": 1}, b"ab", 5, 1.5
print(s.translate(s.maketrans("ATCG", "TAGC")), s.maketrans("ab", "cd"), "".maketrans("ab", "cd", "e"), s.maketrans({"a": "b"}))
print(d.fromkeys(["x", "y"], 3), {}.fromkeys("ab", 0), d)
print(b.fromhex("6162"), b"".fromhex("00ff"), b.translate(b.maketrans(b"ab", b"xy")))
print(n.from_bytes(b"\x01\x02", "big"), (3).from_bytes(b"\x01\x02", "little"), x.fromhex("0x1.8p+1"))
