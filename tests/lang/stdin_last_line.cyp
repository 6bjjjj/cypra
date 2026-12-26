# The last line of the standard input may have no end. The program runs itself; the .out file is what CPython 3.12 prints on Linux and on Windows (without \r in the input).
import subprocess, sys
def child(how: str):
    if how == "read": print(repr(sys.stdin.read()))
    elif how == "lines": print([line for line in sys.stdin])
    elif how == "readlines": print(sys.stdin.readlines())
    elif how == "readline": print(repr(sys.stdin.readline()), repr(sys.stdin.readline()), repr(sys.stdin.readline()))
    elif how == "mixed": print(repr(input()), repr(sys.stdin.read()), repr(sys.stdin.readline()))
    else:
        for line in sys.stdin: sys.stdout.write(line.upper())
        print("|")
if len(sys.argv) > 1: child(sys.argv[1])
else:
    for text in ["a", "a\n", "a\nb", "a\n\n", "\n", "é\nx"]:
        for how in ["read", "lines", "readlines", "readline", "mixed", "copy"]:
            r = subprocess.run([sys.executable, how], input=text.encode(), stdout=subprocess.PIPE)
            print(repr(text), how, r.stdout.decode().replace("\r\n", "\n").strip())
