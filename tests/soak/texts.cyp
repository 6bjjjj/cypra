# Texts of all kinds: formatting, splitting, joining, regular expressions, json, numbers, unicode.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

import json, re
def main():
    rounds = 0
    while go():
        rows = [{"id": i, "name": f"näme {i}", "tags": [str(j) for j in range(i % 5)], "x": i / 7} for i in range(300)]
        t = json.dumps(rows)
        back = json.loads(t)
        if len(back) != 300 or json.dumps(back) != t: print("WRONG")
        words = re.findall(r"[a-zä]+ \d+", t)
        if len(words) != 300: print("WRONG", len(words))
        s = " ".join(w.upper().replace("Ä", "ae")[::-1] for w in words)
        parts = s.split(" ")
        if len(parts) != 600 or len(re.sub(r"\d", "", s)) == len(s): print("WRONG")
        c = "".join(f"{i:5d}|{i / 3:.3f}|{'ab' * (i % 4):>8}|" for i in range(500))
        if c.count("|") != 1500: print("WRONG")
        big = 1
        for i in range(1, 200): big = big * (i % 97 + 1) % (10 ** 17 + 3)
        rounds += 1
    print("rounds", rounds)
