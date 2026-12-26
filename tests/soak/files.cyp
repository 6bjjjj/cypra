# Files that are written, read, renamed and deleted; some are never closed by the program.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

import tempfile, shutil
def left_open(path: str) -> int:
    f = open(path)
    return len(f.readline())
def main():
    rounds = 0
    folder = tempfile.mkdtemp()
    while go():
        for k in range(10):
            path = os.path.join(folder, f"file {k}.txt")
            with open(path, "w") as f:
                for i in range(200): f.write(f"line {i} of file {k}\n")
            if left_open(path) != 17: print("WRONG")
            with open(path, "rb") as f: data = f.read()
            if len(data) < 3000: print("WRONG")
            with open(path, "a") as f: f.write("more")
            lines = open(path).read().split("\n")
            if len(lines) != 201 or lines[-1] != "more": print("WRONG", len(lines))
        try: open(os.path.join(folder, "is not there"))
        except FileNotFoundError: rounds += 1
        if len(os.listdir(folder)) != 10: print("WRONG")
        gone = os.path.join(folder, "sub")
        os.makedirs(os.path.join(gone, "a", "b"), exist_ok=True)
        shutil.rmtree(gone)
    shutil.rmtree(folder, ignore_errors=True)
    print("rounds", rounds)
