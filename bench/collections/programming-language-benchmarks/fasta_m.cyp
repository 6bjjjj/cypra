# the method of fasta_tuned, one thread computes and one writes
import sys
from fasta_tuned import ALU, HOMO_SAPIENS, IUB, random_fasta, repeat_fasta

def compute(ch: Channel[str], n: int):
    ch.send(">TWO IUB ambiguity codes\n")
    seed = random_fasta(b"acgtBDHKMNRSVWY", IUB, 3 * n, 42, ch.send)
    ch.send(">THREE Homo sapiens frequency\n")
    random_fasta(b"acgt", HOMO_SAPIENS, 5 * n, seed, ch.send)
    ch.close()

def write(text: str): print(text, end="")

def main():
    n = int(sys.argv[1])
    ch = Channel[str](64)
    t = spawn compute(ch, n)
    write(">ONE Homo sapiens alu\n")
    repeat_fasta(ALU, 2 * n, write)
    for text in ch: write(text)
    t.join()
