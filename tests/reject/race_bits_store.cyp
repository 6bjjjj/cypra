# error: data race
import bits
b = bytearray(8)
def main():
    b = bytearray(8)
    parallel for i in range(1000): bits.set_u64(b, 0, bits.u64_at(b, 0) + u64(1))
main()
