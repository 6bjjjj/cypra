# 'cypra test' on a file with the Python idiom at the end runs the whole program (here: exits before any test).
# expected: "ok a test", as for a program with an automatically called main(), which 'cypra test' does not call
# happens:  "the program runs" and exit code 7, no test is run: __name__ is "__main__" under 'cypra test' as well
import sys
def main():
    print("the program runs")
    sys.exit(7)
test "a test":
    assert 1 + 1 == 2
if __name__ == "__main__": main()
