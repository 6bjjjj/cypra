# Random numbers of numpy without a seed: every generator starts, and no two are the same
import numpy as np
firsts = set()
for k in range(100):
    r = np.random.default_rng()
    x = r.random()
    if not 0.0 <= x < 1.0: print("outside", x)
    firsts.add(x)
print(len(firsts), len(np.random.default_rng().random(3)))
np.random.seed()
print(0.0 <= np.random.rand() < 1.0)
