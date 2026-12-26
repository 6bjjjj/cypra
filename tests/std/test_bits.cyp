import bits, math
test "bit patterns":
    assert bits.f32_from(0x3F800000) == 1.0 and bits.f32_bits(-2.0) == 0xC0000000 and bits.f64_bits(1.0) == 0x3FF0000000000000 and bits.f64_from(-4611686018427387904) == -2.0
    assert bits.f16_from(0x3C00) == 1.0 and bits.f16_from(0xC000) == -2.0 and bits.f16_from(0x7BFF) == 65504.0 and float(bits.f16_from(0x0001)) == 2.0 ** -24 and math.isinf(bits.f16_from(0x7C00)) and math.isnan(bits.f16_from(0x7E00))
    assert bits.bf16_from(0x3F80) == 1.0 and bits.bf16_from(0xC2F7) == -123.5
    b = b"\x01\x02\x03\x84\x00\x00\xc0\x3f\x00\x00\x00\x00\x00\x00\xf8\xbf"
    assert bits.u16_at(b, 1) == 0x0302 and bits.u32_at(b, 0) == 0x84030201 and bits.i32_at(b, 0) == 0x84030201 - 2 ** 32 and bits.f32_at(b, 4) == 1.5 and bits.f64_at(b, 8) == -1.5
    assert bits.u64_at(b, 4) == 0x3FC00000 and bits.int_at(b, 4) == 0x3FC00000

test "the upper half of a product":
    top = u64(1) << 63
    all: u64 = 0xFFFFFFFFFFFFFFFF
    assert bits.mul_high(top, 6) == 3 and bits.mul_high(all, all) == all - 1 and bits.mul_high(all, 1) == 0 and bits.mul_high(0x123456789ABCDEF0, 0xFEDCBA9876543210) == 0x121FA00AD77D7422

# Blocks: every operation against its meaning, number by number
def words(b: bits.Block) -> list[int]: return [int(b.lo & 0xFFFFFFFF), int(b.lo >> 32), int(b.hi & 0xFFFFFFFF), int(b.hi >> 32)]
def random_block(r: list[u64]) -> bits.Block:
    x = r[0]
    out: list[u64] = []
    for _ in range(2):
        x ^= x << 13
        x ^= x >> 7
        x ^= x << 17
        out.append(x *% 0x2545F4914F6CDD1D)
    r[0] = x
    return bits.Block(out[0], out[1])
def fails(f: fn() -> None) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "no error"
test "blocks":
    r = [u64(88172645463325252)]
    m = 0xFFFFFFFF
    kept: list[bits.Block] = []
    for n in range(300):
        a, b = random_block(r), random_block(r)
        kept.append(a)
        p, q, k = words(a), words(b), n % 32
        assert words(a ^ b) == [x ^ y for x, y in zip(p, q)] and words(a & b) == [x & y for x, y in zip(p, q)] and words(a | b) == [x | y for x, y in zip(p, q)]
        assert words(bits.add_u32(a, b)) == [x + y & m for x, y in zip(p, q)]
        halves = [[int((x.lo if j < 4 else x.hi) >> 16 * (j & 3) & 0xFFFF) for j in range(8)] for x in [a, b, bits.add_u16(a, b), bits.low_bytes(a), bits.high_bytes(a)]]
        singles = [int((a.lo if j < 8 else a.hi) >> 8 * (j & 7) & 255) for j in range(16)]
        assert halves[2] == [x + y & 0xFFFF for x, y in zip(halves[0], halves[1])] and halves[3] == singles[:8] and halves[4] == singles[8:]
        assert bits.sum_bytes(a) == bits.Block(u64(sum(singles[:8])), u64(sum(singles[8:])))
        assert words(bits.shift_u32(a, k)) == [x >> k for x in p] and words(bits.turn_u32(a, k)) == [int((u64(x) >> k | u64(x) << 32 - k) & 0xFFFFFFFF) for x in p]
        s, t, k = bits.add_u64(a, b), bits.turn_u64(a, n % 64), n % 64
        assert s.lo == a.lo +% b.lo and s.hi == a.hi +% b.hi
        assert bits.shift_u64(a, k) == bits.Block(a.lo >> k, a.hi >> k)
        assert t == (bits.Block(a.lo >> k | a.lo << 64 - k, a.hi >> k | a.hi << 64 - k) if k > 0 else a)
        assert bits.swap_u64(a) == bits.Block(bits.swap_bytes(a.lo), bits.swap_bytes(a.hi)) and bits.swap_block(a) == bits.Block(bits.swap_bytes(a.hi), bits.swap_bytes(a.lo))
        assert words(bits.swap_u32(a)) == [int(bits.swap_bytes(u64(x)) >> 32) for x in p] and bits.block_u32(u32(p[0]), u32(p[1]), u32(p[2]), u32(p[3])) == a
        data = [u8(0)] * 20
        bits.set_block(data, n % 5, a)
        assert bits.block_at(data, n % 5) == a and data[n % 5] == int(a.lo & 255) and data[n % 5 + 15] == int(a.hi >> 56) and sum(data[:n % 5]) == 0
        # products without carries: with the instruction and step by step; and what they are
        lo, hi = u64(0), u64(0)
        for i in range(64):
            if b.lo >> i & 1:
                lo ^= a.lo << i
                if i > 0: hi ^= a.lo >> 64 - i
        assert bits.clmul_low(a, b) == bits.Block(lo, hi) and bits.clmul_low(a, b) == bits._clmul(a.lo, b.lo) and bits.clmul_high(a, b) == bits._clmul(a.hi, b.hi)
        c, d = random_block(r), random_block(r)
        assert bits.sha256_rounds(a, b, c) == bits._sha256_rounds(a, b, c) and bits.sha256_words(a, b, c, d) == bits._sha256_words(a, b, c, d) and bits.sha1_words(a, b, c, d) == bits._sha1_words(a, b, c, d)
        for kind in range(4): assert bits.sha1_rounds(a, b, kind) == bits._sha1_rounds(a, b, kind)
        w = words(bits.sha1_e(a, b))
        assert w == q[:3] + [q[3] + (p[3] << 30 | p[3] >> 2) & m]
    all = kept[0]
    for b in kept[1:]: all = all ^ b
    lo = kept[0].lo
    for b in kept[1:]: lo ^= b.lo
    pair = {"a": kept[1]}
    pair["a"].lo = 7            # a value like every struct, in lists, dictionaries and closures
    assert all.lo == lo and pair["a"] == bits.Block(7, kept[1].hi) and [b for b in kept if b == kept[2]] == [kept[2]] and (lambda: all)() == all and str(bits.Block(1, 2)) == "Block(lo=1, hi=2)"
    short = [u8(0)] * 15
    assert fails(lambda: print(bits.block_at(short, 0))) == "IndexError: list index out of range: 16 bytes at index 0, length 15" and fails(lambda: print(bits.turn_u32(all, 32))) == "ValueError: numbers of 32 bits cannot be shifted by 32"
