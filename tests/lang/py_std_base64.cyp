import base64, binascii, struct, hashlib
print(base64.b64encode(b"abc"), base64.b64encode(b"abc").decode(), base64.b64decode("YWJj"), base64.b64decode(b"YWI="), base64.urlsafe_b64encode(b"\xfb\xff"), base64.encodebytes(b"x" * 60), base64.b32encode(b"hi"), base64.b16encode(b"hi"))
print(binascii.hexlify(b"ab"), binascii.unhexlify("6162"), binascii.crc32(b"ab"), binascii.b2a_base64(b"hello"), binascii.a2b_base64(b"aGVsbG8=\n"), binascii.hexlify(b"abc", "-"))
for bad in ["YWJ", "YWJjY"]:
    try: base64.b64decode(bad)
    except binascii.Error as e: print("Error:", e)
try: binascii.unhexlify("abc")
except ValueError as e: print(e)
print(struct.pack(">I", 258), hashlib.md5(b"a").digest(), "é€".encode(), b"tab\t quote' \\ \n", b"it's \"x\"", [b"a"], (b"a", 1), b"", type(b"a").__name__)
print(b"abc" + b"d", b"abc"[1:], b"a,b".split(b","), b"abc".upper(), b"-".join([b"x", b"y"]), bytes(3), bytes([65, 66]))
