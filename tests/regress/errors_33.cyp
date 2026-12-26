# C-ERROR: 'cypra build' cannot write an executable whose name is not ASCII (Windows).
# Copy this file to 日本.cyp and run   cypra build 日本.cyp     ('cypra run' works, it uses an ASCII name in the cache)
# expected: 日本.exe
# actual:   the C compiler rejected the generated code; this is a bug in Cypra ... ld.exe: cannot open output file ????.exe: Invalid argument
# fix: link to an ASCII temporary name and rename it
print("日本")
