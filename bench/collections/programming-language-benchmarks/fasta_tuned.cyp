# list[u8] as buffer, search without branches
import sys

LINE = 60
ROOM = 1 << 16                           # so many bytes are written at once
ALU = (b"GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGGGAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGACCAGCCTGGCCAACATGG"
       b"TGAAACCCCGTCTCTACTAAAAATACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCAGCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAA"
       b"CCCGGGAGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCCAGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA")
IM: u32 = 139968                         # the prescribed generator: seed = (seed * 3877 + 29573) % IM, and seed / IM is the random number

IUB = [0.27, 0.12, 0.12, 0.27] + [0.02] * 11
HOMO_SAPIENS = [0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008]

# Both functions hand the text to `write`, piece by piece
def repeat_fasta(sequence: list[u8], n: int, write: fn(str) -> None):
    s = sequence + sequence[:LINE]
    out = bytes(ROOM)
    size, at = 0, 0
    for left in range(n, 0, -LINE):
        some = min(left, LINE)
        for k in range(some): out[size + k] = s[at + k]
        out[size + some] = 10
        size += some + 1
        at = (at + some) % len(sequence)
        if size > ROOM - LINE - 1:
            write(out[:size].decode())
            size = 0
    write(out[:size].decode())

# n random letters; returns the seed to go on with
def random_fasta(letters: list[u8], chances: list[float], n: int, seed: u32, write: fn(str) -> None) -> u32:
    # Letter k belongs to the seeds from limits[k - 1] up to limits[k]. The rest of the 16 places is never reached.
    limits, table = [i32(IM)] * 16, bytes(16)
    total = 0.0
    for k, p in enumerate(chances):
        total += p
        limits[k] = i32(-int(-total * int(IM) // 1))
        table[k] = letters[k]
    out = bytes(ROOM)
    size = 0
    for left in range(n, 0, -LINE):
        some = min(left, LINE)
        for k in range(size, size + some):
            seed = (seed * 3877 + 29573) % IM
            r = i32(seed)
            place: i32 = 0               # the number of limits that are not above r, counted without a jump
            for limit in limits: place += i32(limit <= r)
            out[k] = table[place & 15]
        out[size + some] = 10
        size += some + 1
        if size > ROOM - LINE - 1:
            write(out[:size].decode())
            size = 0
    write(out[:size].decode())
    return seed

def main():
    def write(text: str): print(text, end="")
    n = int(sys.argv[1])
    print(">ONE Homo sapiens alu")
    repeat_fasta(ALU, 2 * n, write)
    print(">TWO IUB ambiguity codes")
    seed = random_fasta(b"acgtBDHKMNRSVWY", IUB, 3 * n, 42, write)
    print(">THREE Homo sapiens frequency")
    random_fasta(b"acgt", HOMO_SAPIENS, 5 * n, seed, write)
