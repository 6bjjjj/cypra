# EXPECTED: se 3           (Python; std/prelude.cyp defines SystemExit with a field 'code')
# ACTUAL:   error: SystemExit is not an exception class
try: exit(3)
except SystemExit as e: print("se", e.code)
