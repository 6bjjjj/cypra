# SILENT WRONG VALUE: '<<' on u8/u16/u32 drops bits, while every other operation on them raises OverflowError.
# expected (Python): 15360 / 4660. A shift by >= 8 bits is only found at run time, with no hint.
# happens:  0, and then "ValueError: shift count 8 out of range for a 8-bit integer".
# This is what every decoder of varints, lengths, checksums or UTF-16 does with bytes. It cost me a corrupted snapshot in a
# key-value store: n |= (b & 0x7F) << shift. Suggestion: raise OverflowError when bits are lost (as '<<' on int and '*' on
# u8 do; a wrapping '<<%' can stay for hashes), or let a u8/u16 shift widen to int, and reject a constant count >= width.
data = b"\x78\x12\x34"
b = data[0]
shift = 7
print((b & 0x7F) << shift)
print(data[1] << 8 | data[2])
