import hashlib

# (Other std modules are not imported here: the test files next to this one have the same names and would be found first.)
extern def cys_tempdir() -> str
extern def cys_pid() -> int
extern def cys_remove(path: str)

def fails(f: fn() -> None) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "no error"

NAMES = ["md5", "sha1", "sha224", "sha256", "sha384", "sha512", "sha3_224", "sha3_256", "sha3_384", "sha3_512", "blake2b", "blake2s"]
def check(name: str, million: list[u8], two: list[u8], four: list[u8]) -> list[str]: return [hashlib.new(name, m).hexdigest() for m in [b"", b"abc", two, four, million]]
test "examples of the standards":            # FIPS 180-4 and 202, RFC 1321, 3174, 7693: "", "abc", the messages of 448 and 896 bits, a million times "a"
    million = [u8(97)] * 1000000
    two, four = b'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq', b'abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu'
    assert check("md5", million, two, four) == ["d41d8cd98f00b204e9800998ecf8427e", "900150983cd24fb0d6963f7d28e17f72",
        "8215ef0796a20bcaaae116d3876c664a", "03dd8807a93175fb062dfb55dc7d359c",
        "7707d6ae4e027c70eea2a935c2296f21"]
    assert check("sha1", million, two, four) == ["da39a3ee5e6b4b0d3255bfef95601890afd80709", "a9993e364706816aba3e25717850c26c9cd0d89d",
        "84983e441c3bd26ebaae4aa1f95129e5e54670f1", "a49b2446a02c645bf419f995b67091253a04a259",
        "34aa973cd4c4daa4f61eeb2bdbad27316534016f"]
    assert check("sha224", million, two, four) == ["d14a028c2a3a2bc9476102bb288234c415a2b01f828ea62ac5b3e42f", "23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7",
        "75388b16512776cc5dba5da1fd890150b0c6455cb4f58b1952522525", "c97ca9a559850ce97a04a96def6d99a9e0e0e2ab14e6b8df265fc0b3",
        "20794655980c91d8bbb4c1ea97618a4bf03f42581948b2ee4ee7ad67"]
    assert check("sha256", million, two, four) == ["e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1", "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1",
        "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"]
    assert check("sha384", million, two, four) == ["38b060a751ac96384cd9327eb1b1e36a21fdb71114be07434c0cc7bf63f6e1da274edebfe76f65fbd51ad2f14898b95b", "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7",
        "3391fdddfc8dc7393707a65b1b4709397cf8b1d162af05abfe8f450de5f36bc6b0455a8520bc4e6f5fe95b1fe3c8452b", "09330c33f71147e83d192fc782cd1b4753111b173b3b05d22fa08086e3b0f712fcc7c71a557e2db966c3e9fa91746039",
        "9d0e1809716474cb086e834e310a4a1ced149e9c00f248527972cec5704c2a5b07b8b3dc38ecc4ebae97ddd87f3d8985"]
    assert check("sha512", million, two, four) == ["cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e", "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f",
        "204a8fc6dda82f0a0ced7beb8e08a41657c16ef468b228a8279be331a703c33596fd15c13b1b07f9aa1d3bea57789ca031ad85c7a71dd70354ec631238ca3445", "8e959b75dae313da8cf4f72814fc143f8f7779c6eb9f7fa17299aeadb6889018501d289e4900f7e4331b99dec4b5433ac7d329eeb6dd26545e96e55b874be909",
        "e718483d0ce769644e2e42c7bc15b4638e1f98b13b2044285632a803afa973ebde0ff244877ea60a4cb0432ce577c31beb009c5c2c49aa2e4eadb217ad8cc09b"]
    assert check("sha3_224", million, two, four) == ["6b4e03423667dbb73b6e15454f0eb1abd4597f9a1b078e3f5b5a6bc7", "e642824c3f8cf24ad09234ee7d3c766fc9a3a5168d0c94ad73b46fdf",
        "8a24108b154ada21c9fd5574494479ba5c7e7ab76ef264ead0fcce33", "543e6868e1666c1a643630df77367ae5a62a85070a51c14cbf665cbc",
        "d69335b93325192e516a912e6d19a15cb51c6ed5c15243e7a7fd653c"]
    assert check("sha3_256", million, two, four) == ["a7ffc6f8bf1ed76651c14756a061d662f580ff4de43b49fa82d80a4b80f8434a", "3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532",
        "41c0dba2a9d6240849100376a8235e2c82e1b9998a999e21db32dd97496d3376", "916f6061fe879741ca6469b43971dfdb28b1a32dc36cb3254e812be27aad1d18",
        "5c8875ae474a3634ba4fd55ec85bffd661f32aca75c6d699d0cdcb6c115891c1"]
    assert check("sha3_384", million, two, four) == ["0c63a75b845e4f7d01107d852e4c2485c51a50aaaa94fc61995e71bbee983a2ac3713831264adb47fb6bd1e058d5f004", "ec01498288516fc926459f58e2c6ad8df9b473cb0fc08c2596da7cf0e49be4b298d88cea927ac7f539f1edf228376d25",
        "991c665755eb3a4b6bbdfb75c78a492e8c56a22c5c4d7e429bfdbc32b9d4ad5aa04a1f076e62fea19eef51acd0657c22", "79407d3b5916b59c3e30b09822974791c313fb9ecc849e406f23592d04f625dc8c709b98b43b3852b337216179aa7fc7",
        "eee9e24d78c1855337983451df97c8ad9eedf256c6334f8e948d252d5e0e76847aa0774ddb90a842190d2c558b4b8340"]
    assert check("sha3_512", million, two, four) == ["a69f73cca23a9ac5c8b567dc185a756e97c982164fe25859e0d1dcc1475c80a615b2123af1f5f94c11e3e9402c3ac558f500199d95b6d3e301758586281dcd26", "b751850b1a57168a5693cd924b6b096e08f621827444f70d884f5d0240d2712e10e116e9192af3c91a7ec57647e3934057340b4cf408d5a56592f8274eec53f0",
        "04a371e84ecfb5b8b77cb48610fca8182dd457ce6f326a0fd3d7ec2f1e91636dee691fbe0c985302ba1b0d8dc78c086346b533b49c030d99a27daf1139d6e75e", "afebb2ef542e6579c50cad06d2e578f9f8dd6881d7dc824d26360feebf18a4fa73e3261122948efcfd492e74e82e2189ed0fb440d187f382270cb455f21dd185",
        "3c3a876da14034ab60627c077bb98f7e120a2a5370212dffb3385a18d4f38859ed311d0a9d5141ce9cc5c66ee689b266a8aa18ace8282a0e0db596c90b0a7b87"]
    assert check("blake2b", million, two, four) == ["786a02f742015903c6c6fd852552d272912f4740e15847618a86e217f71f5419d25e1031afee585313896444934eb04b903a685b1448b755d56f701afe9be2ce", "ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d17d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923",
        "7285ff3e8bd768d69be62b3bf18765a325917fa9744ac2f582a20850bc2b1141ed1b3e4528595acc90772bdf2d37dc8a47130b44f33a02e8730e5ad8e166e888", "ce741ac5930fe346811175c5227bb7bfcd47f42612fae46c0809514f9e0e3a11ee1773287147cdeaeedff50709aa716341fe65240f4ad6777d6bfaf9726e5e52",
        "98fb3efb7206fd19ebf69b6f312cf7b64e3b94dbe1a17107913975a793f177e1d077609d7fba363cbba00d05f7aa4e4fa8715d6428104c0a75643b0ff3fd3eaf"]
    assert check("blake2s", million, two, four) == ["69217a3079908094e11121d042354a7c1f55b6482ca1a51e1b250dfd1ed0eef9", "508c5e8c327c14e2e1a72ba34eeb452f37458b209ed63a294d999b4c86675982",
        "6f4df5116a6f332edab1d9e10ee87df6557beab6259d7663f3bcd5722c13f189", "358dd2ed0780d4054e76cb6f3a5bce2841e8e2f547431d4d09db21b66d941fc7",
        "bec0c0e6cde5b67acb73b81f79a67a4079ae1c60dac9d2661af18e9f8b50dfa5"]
    assert hashlib.shake_128(b"").hexdigest(32) == "7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef26" and hashlib.shake_128(million).hexdigest(400)[-32:] == "b2530077b236ce88afcccda08ad6d75e"
    assert hashlib.shake_256(b"").hexdigest(32) == "46b9dd2b0ba88d13233b3feb743eeb243fcd52ea62b81b82b50c27646ed5762f" and hashlib.shake_256(million).hexdigest(400)[-32:] == "e6cbc0a0862cc769239a89f9db085b78"
    assert hashlib.new("sha512_224", b"abc").hexdigest() == "4634270f707b6a54daae7530460842e20e37ed265ceee9a43e8924aa" and hashlib.new("SHA512-256", b"abc").hexdigest() == "53048e2681941ef99b2e29b76b4c7dabe4c2d0c634fc6d46e0e2f13107e7af23"
    assert hashlib.pbkdf2_hmac("sha1", b"password", b"salt", 4096).hex() == "4b007901b765489abead49d926f721d065a429c1"                                       # RFC 6070
    assert hashlib.pbkdf2_hmac("sha256", b"passwd", b"salt", 1, 64).hex() == "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783"

# Every length around the block boundaries: the digests are folded into one hash; the expected values come from Python.
def folded(name: str) -> str:
    all = hashlib.new(name)
    data: list[u8] = []
    for i in range(300):
        all.update(hashlib.new(name, data).digest())
        data.append(u8(i * 7 & 255))
    return all.hexdigest()[:16]
test "all lengths":
    assert [folded(n) for n in NAMES] == ["b9d5b0ec0d207bb9", "d86f432ef2b3a77b", "d62fdab79503c379", "f65f14b090e80501", "cb5c261a5471690f", "8dbfff7fba0e8bdb", "28c6b182239f43b2", "11ca3a3271cce6a3", "9572255c3f2cfe28", "94cc5ae8d1dcafd7", "10bf9c07a848dee4", "7a6570e94404b612"]

test "pieces, copy, digest twice":
    data = [u8(i % 251) for i in range(1000)]
    for name in NAMES:
        whole = hashlib.new(name, data).hexdigest()
        for step in [1, 3, 64, 65, 127, 128, 129, 999]:
            h = hashlib.new(name)
            for i in range(0, len(data), step): h.update(data[i:i + step])
            assert h.hexdigest() == whole and h.hexdigest() == whole
        h = hashlib.new(name, data[:500])
        g = h.copy()
        h.update(data[500:])
        assert h.hexdigest() == whole and g.hexdigest() == hashlib.new(name, data[:500]).hexdigest()
        assert len(h.digest()) == h.digest_size and h.name == name
    assert hashlib.sha256().block_size == 64 and hashlib.sha512().block_size == 128

test "helpers and errors":
    assert hashlib.sha256_hex("héllo") == hashlib.sha256_hex("héllo".encode()) and hashlib.md5_hex("") == "d41d8cd98f00b204e9800998ecf8427e"
    assert hashlib.sha1_hex("abc") == "a9993e364706816aba3e25717850c26c9cd0d89d" and hashlib.sha512_hex(b"abc") == hashlib.sha512(b"abc").hexdigest()
    assert hashlib.new("SHA-256", b"abc").hexdigest() == hashlib.sha256_hex("abc")
    assert fails(lambda: print(hashlib.new("sha7"))) == "ValueError: unsupported hash type sha7"
    p = f"{cys_tempdir()}/cypra_hash_{cys_pid()}"
    with open(p, "wb") as f: f.write_bytes([u8(1)] * 300000)
    assert hashlib.file_digest(p).hexdigest() == hashlib.sha256([u8(1)] * 300000).hexdigest()
    with open(p, "rb") as f: assert hashlib.file_digest(f, hashlib.sha3_256).hexdigest() == hashlib.sha3_256([u8(1)] * 300000).hexdigest()
    cys_remove(p)

# Each way of computing, whatever the processor has: with its instructions for SHA or, where it has none, what the module bits does instead; and the ordinary way
test "ways to compute":
    seed = 5
    for n in range(200):
        seed = seed * 1103515245 + 12345 & 0x7FFFFFFF
        size = n * 13 + (seed >> 16) % 64
        d = [u8((seed >> 7) * (i + 3) >> 5 & 255) for i in range(size)]
        at = (seed >> 9) % 40
        a: list[u32] = [u32(i * 0x01234567 & 0xFFFFFFFF) for i in range(8)]
        b, c, e = a[:5], a[:5], a[:]
        x, y = hashlib._sha256_steps(a, d, at), hashlib._sha256_plain(e, d, at)
        assert x == y and a == e and x == at + max(size - at, 0) // 64 * 64
        x, y = hashlib._sha1_steps(b, d, at), hashlib._sha1_plain(c, d, at)
        assert x == y and b == c

test "blake2 with parameters, errors":
    assert hashlib.blake2b(b"abc", digest_size=20, key=b"key", salt=b"salt", person=b"me").hexdigest() == "612c276bb1dc743547d3018eee41e28bd58afb27"
    assert hashlib.blake2s(b"abc", digest_size=7, key=b"k" * 32, fanout=3, depth=2, leaf_size=4096, node_offset=5, node_depth=1, inner_size=32, last_node=True).hexdigest() == "5546674d7ed89e"
    assert fails(lambda: print(hashlib.blake2b(digest_size=65))) == "ValueError: digest_size must be between 1 and 64 bytes" and fails(lambda: print(hashlib.blake2s(salt=b"123456789"))) == "ValueError: maximum salt length is 8 bytes"
    assert fails(lambda: print(hashlib.shake_128().digest())) == "TypeError: digest() missing required argument 'length' (pos 1)" and fails(lambda: print(hashlib.sha256().digest(3))) == "TypeError: HASH.digest() takes no arguments (1 given)"
    assert hashlib.algorithms_guaranteed <= hashlib.algorithms_available and len(hashlib.algorithms_guaranteed) == 14

def in_thread(n: int) -> str: return hashlib.sha256([u8(n)] * 100).hexdigest()
test "usable in spawned threads":
    ts = [spawn in_thread(i) for i in range(4)]
    assert [t.join() for t in ts] == [in_thread(i) for i in range(4)]
