import base64

def problem(f: fn() -> list[u8]) -> str:
    try: f()
    except ValueError as e: return str(e)
    return ""

test "encode":
    assert [base64.b64encode(s) for s in ["", "a", "ab", "abc", "abcd"]] == [b"", b"YQ==", b"YWI=", b"YWJj", b"YWJjZA=="]
    assert base64.b64encode("héllo") == b"aMOpbGxv" and base64.b64encode(b"\xfb\xff\xfe") == b"+//+"
    assert base64.urlsafe_b64encode(b"\xfb\xff\xfe") == b"-__-" and base64.b64encode(b"\xfb\xff\xfe", "!?") == b"!??!"
    assert base64.standard_b64encode("abc") == b"YWJj"

test "decode":
    assert base64.b64decode("aMOpbGxv").decode() == "héllo" and base64.b64decode("") == b""
    assert base64.b64decode("YW\nJj\r\n") == b"abc" and base64.b64decode("Y*Q==") == b"a"
    assert base64.urlsafe_b64decode("-__-") == b"\xfb\xff\xfe" and base64.standard_b64decode("YQ==") == b"a"
    assert problem(lambda: base64.b64decode("YWJ")) == "Incorrect padding"
    assert problem(lambda: base64.b64decode("YWJjY")).startswith("Invalid base64-encoded string: number of data characters (5)")
    assert problem(lambda: base64.b64decode("YW\nJj", validate=True)) == "Only base64 data is allowed"
    assert problem(lambda: base64.b64decode("YQ==YQ==", validate=True)) == "Excess data after padding"
    assert problem(lambda: base64.b64decode("=YWJ", validate=True)) == "Leading padding not allowed"
    assert problem(lambda: base64.b64decode("YWJj=", validate=True)) == "Excess padding not allowed"

test "all bytes there and back":
    for n in range(70):
        d = [u8((i * 37 + n * 11) % 256) for i in range(n)]
        assert base64.b64decode(base64.b64encode(d), validate=True) == d
        assert base64.urlsafe_b64decode(base64.urlsafe_b64encode(d)) == d
        assert base64.b32decode(base64.b32encode(d)) == d
        assert base64.b16decode(base64.b16encode(d)) == d

test "base32 and base16":
    assert base64.b32encode("hello") == b"NBSWY3DP" and base64.b32encode("hi") == b"NBUQ====" and base64.b32encode("") == b""
    assert base64.b32decode("nbuq====", casefold=True) == b"hi"
    assert problem(lambda: base64.b32decode("nbuq====")) == "Non-base32 digit found"
    assert problem(lambda: base64.b32decode("NBU")) == "Incorrect padding" and problem(lambda: base64.b32decode("NBUQ=A==")) == "Non-base32 digit found"
    assert base64.b16encode("AZ\n") == b"415A0A" and base64.b16decode("415a0A", casefold=True) == b"AZ\n"
    assert problem(lambda: base64.b16decode("4g")) == "Non-base16 digit found" and problem(lambda: base64.b16decode("414")) == "Odd-length string"
