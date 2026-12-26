# Run:      cypra build bug_06.cyp -o no_such_folder/x.exe
# EXPECTED: cannot write no_such_folder/x.exe (the folder does not exist), or the folder is created
# ACTUAL:   "the C compiler rejected the generated code; this is a bug in Cypra (kept in ...)" and the output of ld
print(1)
