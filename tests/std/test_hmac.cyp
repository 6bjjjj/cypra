import hmac
from hmac import hashlib

test "hmac":
    assert hmac.new(b"key", b"The quick brown fox jumps over the lazy dog", "sha256").hexdigest() == "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8"
    assert hmac.new(b"key", b"The quick brown fox jumps over the lazy dog", hashlib.md5).hexdigest() == "80070713463e7749b90c2dc24911e275"
    key = [u8(i) for i in range(200)]
    h = hmac.new(key, b"", "sha512")
    h.update(b"ab")
    c = h.copy()
    h.update(b"c")
    assert h.digest() == hmac.digest(key, b"abc", "sha512") and c.digest() == hmac.digest(key, b"ab", "sha512")
    assert h.hexdigest()[:16] == "4319a6f0a1f256bd" and h.name == "hmac-sha512" and h.digest_size == 64 and h.block_size == 128
    assert hmac.compare_digest("abc", "abc") and not hmac.compare_digest(b"abc", b"abd") and not hmac.compare_digest(b"a", b"ab")
