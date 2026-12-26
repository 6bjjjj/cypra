# Planets that attract one another: the program of bench/python with as few changes as Numba needs: @njit, one array of NumPy with a row for each body in place of the objects
import time
import numpy as np
from numba import njit

X, Y, Z, VX, VY, VZ, MASS = range(7)

@njit
def energy(b):
    e = 0.0
    for i in range(len(b)):
        e += 0.5 * b[i, MASS] * (b[i, VX] * b[i, VX] + b[i, VY] * b[i, VY] + b[i, VZ] * b[i, VZ])
        for j in range(i + 1, len(b)):
            dx, dy, dz = b[i, X] - b[j, X], b[i, Y] - b[j, Y], b[i, Z] - b[j, Z]
            e -= b[i, MASS] * b[j, MASS] / (dx * dx + dy * dy + dz * dz) ** 0.5
    return e

@njit
def advance(b, dt, steps):
    n = len(b)
    for _ in range(steps):
        for i in range(n):
            for j in range(i + 1, n):
                dx, dy, dz = b[i, X] - b[j, X], b[i, Y] - b[j, Y], b[i, Z] - b[j, Z]
                d2 = dx * dx + dy * dy + dz * dz
                mag = dt / (d2 * d2 ** 0.5)
                b[i, VX] -= dx * b[j, MASS] * mag
                b[i, VY] -= dy * b[j, MASS] * mag
                b[i, VZ] -= dz * b[j, MASS] * mag
                b[j, VX] += dx * b[i, MASS] * mag
                b[j, VY] += dy * b[i, MASS] * mag
                b[j, VZ] += dz * b[i, MASS] * mag
        for i in range(n):
            b[i, X] += dt * b[i, VX]
            b[i, Y] += dt * b[i, VY]
            b[i, Z] += dt * b[i, VZ]

def main():
    pi = 3.141592653589793
    sun, year = 4 * pi * pi, 365.24
    rows = [(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, sun),
        (4.84143144246472090, -1.16032004402742839, -0.103622044471123109, 0.00166007664274403694 * year, 0.00769901118419740425 * year, -0.0000690460016972063023 * year, 0.000954791938424326609 * sun),
        (8.34336671824457987, 4.12479856412430479, -0.403523417114321381, -0.00276742510726411831 * year, 0.00499852801234917238 * year, 0.0000230417297573763929 * year, 0.000285885980666130812 * sun),
        (12.8943695621391310, -15.1111514016986312, -0.223307578892655734, 0.00296460137564761618 * year, 0.00237847173959480950 * year, -0.0000296589568540237556 * year, 0.0000436624404335156298 * sun),
        (15.3796971148509165, -25.9193146099879641, 0.179258772950371181, 0.00268067772490389322 * year, 0.00162824170038242295 * year, -0.0000951592254519715870 * year, 0.0000515138902046611451 * sun)]
    b = np.array(rows)
    t = time.perf_counter(); advance(b.copy(), 0.01, 1); energy(b); print("compile", time.perf_counter() - t)
    for k in range(3): b[0, VX + k] = -float((b[:, VX + k] * b[:, MASS]).sum()) / sun
    t = time.perf_counter()
    advance(b, 0.01, 3000000)
    print("steps", time.perf_counter() - t, "check", round(energy(b), 9))

main()
