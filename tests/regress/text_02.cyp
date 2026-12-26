# missing feature: print(..., file=sys.stderr) (and file=f for an open file, flush=True)
# expected: "oops" on standard error, "line" in the file. This is how every Python command-line tool reports errors.
# happens:  "print() has no parameter 'file'"; the message does not mention eprint() or f.write()
import sys
print("oops", file=sys.stderr)
print("progress", end="", flush=True)
with open("bug_02.txt", "w") as f:
    print("line", 1, file=f)
