# error: this format has a code that struct does not know
import struct
print(struct.unpack("<z", b"a"))
