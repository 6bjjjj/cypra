# Child processes that are started, read and forgotten.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

import subprocess, sys
def main():
    rounds = 0
    shell = ["cmd", "/c", "echo hello"] if sys.platform == "win32" else ["sh", "-c", "echo hello"]
    while go():
        r = subprocess.run(shell, capture_output=True, text=True)
        if r.stdout.strip() != "hello": print("WRONG", r.stdout)
        p = subprocess.Popen(shell, stdout=subprocess.PIPE)
        p.wait()
        rounds += 1
    print("rounds", rounds)
