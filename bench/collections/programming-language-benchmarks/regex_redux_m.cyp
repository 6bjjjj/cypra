# module re, a thread for each pattern
import re
import sys
from regex_redux import CHANGES, VARIANTS

def change(text: str) -> int:
    for pattern, new in CHANGES: text = re.sub(pattern, new, text)
    return len(text)

def main():
    with open(sys.argv[1]) as f: text = f.read()
    clean = re.sub(">.*\n|\n", "", text)
    patterns = ["", *VARIANTS]           # "" stands for the changes, which take the most time
    numbers = parallel [len(re.findall(p, clean)) if p else change(clean) for p in patterns]
    for v, n in zip(VARIANTS, numbers[1:]): print(v, n)
    print(f"\n{len(text)}\n{len(clean)}\n{numbers[0]}")
