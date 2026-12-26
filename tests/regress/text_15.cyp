# small differences from Python that give another result without an error
# expected (Python 3.12): 1.0 True 1
# was:                    0.9999999999999999 False 1.0     (sum() of floats is compensated since Python 3.12; isnumeric() ignored
#                         fractions and other numeric characters). Still 1.0: min() and max() of int and float turn the int into a float
print(sum([0.1] * 10), "½".isnumeric(), min(1, 2.5))
