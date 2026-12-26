# FIXED in the 12:27 compiler: a file named like a standard module (tests/std/heapq.cyp) could not import that module.
# STILL THERE: a *different* module of the same directory shadows the standard one. tests/std/fractions.cyp says
# 'from bigint import big' and gets tests/std/bigint.cyp (a test file) instead of std/bigint.cyp; it works only because imported
# names are re-exported, and 'cypra test tests/std/fractions.cyp' also runs the 11 tests of the imported file.
# Expected: 'cypra test f.cyp' runs the tests of f.cyp only.
# Reproduce: cypra test tests/std/fractions.cyp   -> "16 passed" although the file has 5 tests
