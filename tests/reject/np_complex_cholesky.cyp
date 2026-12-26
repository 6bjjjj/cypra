# error: takes no complex matrices
import numpy as np
print(np.linalg.cholesky(np.array([[np.complex128(1.0, 0.0)]])))
