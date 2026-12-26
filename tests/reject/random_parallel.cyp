# error: data race
# The functions of random share one generator: a parallel loop needs a Random(seed) per iteration
import random
xs = [0.0] * 100
parallel for i in range(100):
    xs[i] = random.random()
