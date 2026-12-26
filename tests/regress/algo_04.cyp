# EXPECTED: prints 6, then "step 0" ... : an un-annotated parameter with the default None, used only after a None check
# HAPPENS:  error: cannot tell the type of this value yet (at report(i)) for the call that leaves report out;
#           'if report is not None' cannot be true there, so the block should not be checked (as with isinstance).
def work(n, report=None):
    total = 0
    for i in range(n):
        if report is not None:
            report(i)
        total += i
    return total
print(work(4))
print(work(2, report=lambda i: print("step", i)))
