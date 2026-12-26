# error: write the format of struct.unpack() as a literal text in the call
import struct
f = input()
print(struct.unpack(f, b"abcd"))
