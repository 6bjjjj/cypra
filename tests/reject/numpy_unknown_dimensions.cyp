# error: the number of dimensions has to be known while compiling
import numpy as np
n = [2, 3]
print(np.zeros(tuple(n)))
