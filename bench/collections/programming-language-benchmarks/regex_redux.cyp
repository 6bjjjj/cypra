# module re
import re
import sys

VARIANTS = ["agggtaaa|tttaccct", "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t", "ag[act]gtaaa|tttac[agt]ct",
            "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct", "agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct",
            "agggtaa[cgt]|[acg]ttaccct"]
CHANGES = [("tHa[Nt]", "<4>"), ("aND|caN|Ha[DS]|WaS", "<3>"), ("a[NSt]|BY", "<2>"), ("<[^>]*>", "|"), (r"\|[^|][^|]*\|", "-")]

def main():
    with open(sys.argv[1]) as f: text = f.read()
    size = len(text)
    text = re.sub(">.*\n|\n", "", text)
    clean = len(text)
    for v in VARIANTS: print(v, len(re.findall(v, text)))
    for pattern, new in CHANGES: text = re.sub(pattern, new, text)
    print(f"\n{size}\n{clean}\n{len(text)}")
