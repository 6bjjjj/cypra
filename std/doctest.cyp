# doctest: Cypra does not run the examples in the texts of functions yet. A program that calls testmod() works as before and is told so once.
from sys import stderr

struct TestResults:
    failed: int
    attempted: int

_told = [False]

def testmod(m=None, name=None, globs=None, verbose=None, report=True, optionflags=0, raise_on_error=False, exclude_empty=False) -> TestResults:
    if not _told[0]: print("doctest: the examples in this program were not run", file=stderr)
    _told[0] = True
    return TestResults(0, 0)
ELLIPSIS = 8
NORMALIZE_WHITESPACE = 4
IGNORE_EXCEPTION_DETAIL = 32
SKIP = 16
