# five pairs at once, twice in a step, the bodies side by side in lists of 8
import sys
from math import pi, sqrt

SOLAR_MASS = 4 * pi * pi
DAYS_PER_YEAR = 365.24
DT = 0.01
LANES = 8                                # place k holds body k % 5; the compiler puts each step of `for k in range(LANES)` into vectors

BODIES = [
    [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0],
    [4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01,
     1.66007664274403694e-03, 7.69901118419740425e-03, -6.90460016972063023e-05, 9.54791938424326609e-04],
    [8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01,
     -2.76742510726862411e-03, 4.99852801234917238e-03, 2.30417297573763929e-05, 2.85885980666130812e-04],
    [1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01,
     2.96460137564761618e-03, 2.37847173959480950e-03, -2.96589568540237556e-05, 4.36624404335156298e-05],
    [1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01,
     2.68067772490389322e-03, 1.62824170038242295e-03, -9.51592254519715870e-05, 5.15138902046611451e-05]]

class Bodies:
    x: list[float]
    y: list[float]
    z: list[float]
    vx: list[float]
    vy: list[float]
    vz: list[float]
    mass: list[float]

def lanes(column: int, factor: float) -> list[float]: return [BODIES[k % 5][column] * factor for k in range(LANES)]

def solar_system() -> Bodies:
    b = Bodies(lanes(0, 1.0), lanes(1, 1.0), lanes(2, 1.0), lanes(3, DAYS_PER_YEAR), lanes(4, DAYS_PER_YEAR), lanes(5, DAYS_PER_YEAR), lanes(6, SOLAR_MASS))
    # the sun gets the speed that keeps the centre of the system where it is
    b.vx[0] = b.vx[5] = -sum(b.vx[k] * b.mass[k] for k in range(5)) / SOLAR_MASS
    b.vy[0] = b.vy[5] = -sum(b.vy[k] * b.mass[k] for k in range(5)) / SOLAR_MASS
    b.vz[0] = b.vz[5] = -sum(b.vz[k] * b.mass[k] for k in range(5)) / SOLAR_MASS
    return b

def energy(b: Bodies) -> float:
    e = 0.0
    for i in range(5):
        e += 0.5 * b.mass[i] * (b.vx[i] * b.vx[i] + b.vy[i] * b.vy[i] + b.vz[i] * b.vz[i])
        for j in range(i + 1, 5):
            dx, dy, dz = b.x[i] - b.x[j], b.y[i] - b.y[j], b.z[i] - b.z[j]
            e -= b.mass[i] * b.mass[j] / sqrt(dx * dx + dy * dy + dz * dz)
    return e

# up1(a, out) puts body k + 1 at place k of out, down1 body k - 1, and so on
def up1(a: list[float], out: list[float]): out[0], out[1], out[2], out[3], out[4], out[5], out[6], out[7] = a[1], a[2], a[3], a[4], a[0], a[1], a[2], a[3]
def up2(a: list[float], out: list[float]): out[0], out[1], out[2], out[3], out[4], out[5], out[6], out[7] = a[2], a[3], a[4], a[0], a[1], a[2], a[3], a[4]
def down1(a: list[float], out: list[float]): out[0], out[1], out[2], out[3], out[4], out[5], out[6], out[7] = a[4], a[0], a[1], a[2], a[3], a[4], a[0], a[1]
def down2(a: list[float], out: list[float]): out[0], out[1], out[2], out[3], out[4], out[5], out[6], out[7] = a[3], a[4], a[0], a[1], a[2], a[3], a[4], a[0]

# Five is odd: each pair is (k, k + 1) or (k, k + 2) for exactly one k. Speeds are per step here, masses contain the square of a step.
def advance(b: Bodies, steps: int):
    x, y, z, vx, vy, vz, m = [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES
    for k in range(LANES):
        x[k], y[k], z[k], m[k] = b.x[k], b.y[k], b.z[k], b.mass[k] * (DT * DT)
        vx[k], vy[k], vz[k] = b.vx[k] * DT, b.vy[k] * DT, b.vz[k] * DT
    m1, m2 = [0.0] * LANES, [0.0] * LANES
    up1(m, m1)
    up2(m, m2)
    x1, y1, z1, x2, y2, z2 = [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES
    fx, fy, fz, gx, gy, gz = [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES
    hx, hy, hz, jx, jy, jz = [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES
    ax, ay, az, cx, cy, cz = [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES, [0.0] * LANES
    for _ in range(steps):
        up1(x, x1); up1(y, y1); up1(z, z1)
        up2(x, x2); up2(y, y2); up2(z, z2)
        for k in range(LANES):
            dx, dy, dz = x[k] - x1[k], y[k] - y1[k], z[k] - z1[k]
            d2 = dx * dx + dy * dy + dz * dz
            near = 1.0 / (d2 * sqrt(d2))
            ex, ey, ez = x[k] - x2[k], y[k] - y2[k], z[k] - z2[k]
            e2 = ex * ex + ey * ey + ez * ez
            far = 1.0 / (e2 * sqrt(e2))
            fx[k], fy[k], fz[k] = dx * m1[k] * near, dy * m1[k] * near, dz * m1[k] * near
            gx[k], gy[k], gz[k] = dx * m[k] * near, dy * m[k] * near, dz * m[k] * near
            hx[k], hy[k], hz[k] = ex * m2[k] * far, ey * m2[k] * far, ez * m2[k] * far
            jx[k], jy[k], jz[k] = ex * m[k] * far, ey * m[k] * far, ez * m[k] * far
        down1(gx, ax); down1(gy, ay); down1(gz, az)
        down2(jx, cx); down2(jy, cy); down2(jz, cz)
        for k in range(LANES):
            vx[k] += (ax[k] - fx[k]) + (cx[k] - hx[k])
            vy[k] += (ay[k] - fy[k]) + (cy[k] - hy[k])
            vz[k] += (az[k] - fz[k]) + (cz[k] - hz[k])
            x[k] += vx[k]
            y[k] += vy[k]
            z[k] += vz[k]
    for k in range(LANES):
        b.x[k], b.y[k], b.z[k] = x[k], y[k], z[k]
        b.vx[k], b.vy[k], b.vz[k] = vx[k] / DT, vy[k] / DT, vz[k] / DT

def main():
    b = solar_system()
    print(f"{energy(b):.9f}")
    advance(b, int(sys.argv[1]))
    print(f"{energy(b):.9f}")
main()
