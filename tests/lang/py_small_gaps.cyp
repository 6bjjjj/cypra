# Joined byte literals
a = b"ab" b"\x00\xff" b"cd"
print(len(a), list(a))
data = {"k": b"12" b"34"}
print(data["k"][3], len(b"" b""))
