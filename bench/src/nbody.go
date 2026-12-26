package main
import ("fmt"; "math")
type Body struct{ x, y, z, vx, vy, vz, mass float64 }
const PI = 3.141592653589793
const SOLAR_MASS = 4 * PI * PI
const DAYS = 365.24
func energy(bs []Body) float64 { e := 0.0
	for i := range bs { b := &bs[i]; e += 0.5 * b.mass * (b.vx*b.vx + b.vy*b.vy + b.vz*b.vz)
		for j := i + 1; j < len(bs); j++ { c := &bs[j]; dx, dy, dz := b.x-c.x, b.y-c.y, b.z-c.z; e -= b.mass * c.mass / math.Sqrt(dx*dx+dy*dy+dz*dz) } }
	return e }
func advance(bs []Body, dt float64) {
	for i := range bs { b := &bs[i]
		for j := i + 1; j < len(bs); j++ { c := &bs[j]; dx, dy, dz := b.x-c.x, b.y-c.y, b.z-c.z; d2 := dx*dx + dy*dy + dz*dz; mag := dt / (d2 * math.Sqrt(d2))
			b.vx -= dx * c.mass * mag; b.vy -= dy * c.mass * mag; b.vz -= dz * c.mass * mag
			c.vx += dx * b.mass * mag; c.vy += dy * b.mass * mag; c.vz += dz * b.mass * mag }
		b.x += dt * b.vx; b.y += dt * b.vy; b.z += dt * b.vz } }
func main() { bs := []Body{
{0, 0, 0, 0, 0, 0, SOLAR_MASS},
{4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03 * DAYS, 7.69901118419740425e-03 * DAYS, -6.90460016972063023e-05 * DAYS, 9.54791938424326609e-04 * SOLAR_MASS},
{8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726241080e-03 * DAYS, 4.99852801234917238e-03 * DAYS, 2.30417297573763929e-05 * DAYS, 2.85885980666130812e-04 * SOLAR_MASS},
{1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03 * DAYS, 2.37847173959480950e-03 * DAYS, -2.96589568540237556e-05 * DAYS, 4.36624404335156298e-05 * SOLAR_MASS},
{1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03 * DAYS, 1.62824170038242295e-03 * DAYS, -9.51592254519715870e-05 * DAYS, 5.15138902046611451e-05 * SOLAR_MASS},
}
	px, py, pz := 0.0, 0.0, 0.0; for _, b := range bs { px += b.vx * b.mass; py += b.vy * b.mass; pz += b.vz * b.mass }
	bs[0].vx, bs[0].vy, bs[0].vz = -px/SOLAR_MASS, -py/SOLAR_MASS, -pz/SOLAR_MASS
	fmt.Printf("%.9f\n", energy(bs)); for i := 0; i < 5000000; i++ { advance(bs, 0.01) }; fmt.Printf("%.9f\n", energy(bs)) }
