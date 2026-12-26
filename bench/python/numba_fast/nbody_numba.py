# Planets that attract one another (the program of the benchmarks game) for Numba, one thread
import os
# LLVM's second vectorizer (SLP) joins equal steps on x, y and on two pairs into vector registers.
# Numba leaves it off; here it makes the program about a third quicker. It must be set before the import.
os.environ["NUMBA_SLP_VECTORIZE"] = "1"
import time
from math import sqrt
import numpy as np
from numba import njit

# Without fastmath: with it the program was 1 to 2 percent slower in every comparison
FAST = dict(error_model="numpy", boundscheck=False)

# The number of bodies is a constant of the compiled code: LLVM unrolls both loops over the bodies
BODIES = 5
X, Y, Z, VX, VY, VZ, MASS = range(7)

@njit(**FAST)
def energy(b):
    e = 0.0
    for i in range(BODIES):
        e += 0.5 * b[i, MASS] * (b[i, VX] * b[i, VX] + b[i, VY] * b[i, VY] + b[i, VZ] * b[i, VZ])
        for j in range(i + 1, BODIES):
            dx = b[i, X] - b[j, X]
            dy = b[i, Y] - b[j, Y]
            dz = b[i, Z] - b[j, Z]
            e -= b[i, MASS] * b[j, MASS] / sqrt(dx * dx + dy * dy + dz * dz)
    return e

@njit(**FAST)
def advance(bodies, dt, steps):
    # A copy with a shape known to the compiler: every place in it is a fixed address that nothing else
    # can touch, so the values stay in registers through a step (a third quicker than working in the argument itself)
    b = np.empty((BODIES, 7))
    for i in range(BODIES):
        for k in range(7):
            b[i, k] = bodies[i, k]
    for _ in range(steps):
        for i in range(BODIES):
            for j in range(i + 1, BODIES):
                dx = b[i, X] - b[j, X]
                dy = b[i, Y] - b[j, Y]
                dz = b[i, Z] - b[j, Z]
                d2 = dx * dx + dy * dy + dz * dz
                mag = dt / (d2 * sqrt(d2))
                mi = b[i, MASS] * mag
                mj = b[j, MASS] * mag
                b[i, VX] -= dx * mj
                b[i, VY] -= dy * mj
                b[i, VZ] -= dz * mj
                b[j, VX] += dx * mi
                b[j, VY] += dy * mi
                b[j, VZ] += dz * mi
        for i in range(BODIES):
            b[i, X] += dt * b[i, VX]
            b[i, Y] += dt * b[i, VY]
            b[i, Z] += dt * b[i, VZ]
    for i in range(BODIES):
        for k in range(7):
            bodies[i, k] = b[i, k]

def start():
    pi = 3.141592653589793
    sun, year = 4 * pi * pi, 365.24
    bodies = np.array([[0.0, 0.0, 0.0, 0.0, 0.0, 0.0, sun],
        [4.84143144246472090, -1.16032004402742839, -0.103622044471123109, 0.00166007664274403694 * year, 0.00769901118419740425 * year, -0.0000690460016972063023 * year, 0.000954791938424326609 * sun],
        [8.34336671824457987, 4.12479856412430479, -0.403523417114321381, -0.00276742510726411831 * year, 0.00499852801234917238 * year, 0.0000230417297573763929 * year, 0.000285885980666130812 * sun],
        [12.8943695621391310, -15.1111514016986312, -0.223307578892655734, 0.00296460137564761618 * year, 0.00237847173959480950 * year, -0.0000296589568540237556 * year, 0.0000436624404335156298 * sun],
        [15.3796971148509165, -25.9193146099879641, 0.179258772950371181, 0.00268067772490389322 * year, 0.00162824170038242295 * year, -0.0000951592254519715870 * year, 0.0000515138902046611451 * sun]])
    for k in (VX, VY, VZ):
        bodies[0, k] = -sum([b[k] * b[MASS] for b in bodies.tolist()]) / sun
    return bodies

def main():
    bodies = start()
    trial = bodies.copy()
    t = time.perf_counter()
    advance(trial, 0.01, 3)
    energy(trial)
    compiled = time.perf_counter() - t
    t = time.perf_counter()
    advance(bodies, 0.01, 3000000)
    t = time.perf_counter() - t
    print("steps", t, "check", round(energy(bodies), 9))
    print("compile", compiled)

if __name__ == "__main__":
    main()
