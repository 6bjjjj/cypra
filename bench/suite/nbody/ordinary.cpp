// N-body: the four giant planets around the sun, symplectic Euler steps.
#include <cmath>
#include <cstdio>
#include <vector>

namespace {

constexpr double kPi = 3.141592653589793;
constexpr double kSolarMass = 4 * kPi * kPi;
constexpr double kDaysPerYear = 365.24;
constexpr int kSteps = 8'000'000;

struct Body {
    double x, y, z;
    double vx, vy, vz;
    double mass;

    Body(double x, double y, double z, double vx, double vy, double vz, double mass)
        : x(x), y(y), z(z),
          vx(vx * kDaysPerYear), vy(vy * kDaysPerYear), vz(vz * kDaysPerYear),
          mass(mass * kSolarMass) {}
};

std::vector<Body> make_system() {
    return {
        Body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0),  // sun
        Body(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01,
             1.66007664274403694e-03, 7.69901118419740425e-03, -6.90460016972063023e-05,
             9.54791938424326609e-04),  // jupiter
        Body(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01,
             -2.76742510726241080e-03, 4.99852801234917238e-03, 2.30417297573763929e-05,
             2.85885980666130812e-04),  // saturn
        Body(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01,
             2.96460137564761618e-03, 2.37847173959480950e-03, -2.96589568540237556e-05,
             4.36624404335156298e-05),  // uranus
        Body(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01,
             2.68067772490389322e-03, 1.62824170038242295e-03, -9.51592254519715870e-05,
             5.15138902046611451e-05),  // neptune
    };
}

void offset_momentum(std::vector<Body>& bodies) {
    double px = 0.0, py = 0.0, pz = 0.0;
    for (const Body& b : bodies) {
        px += b.vx * b.mass;
        py += b.vy * b.mass;
        pz += b.vz * b.mass;
    }
    Body& sun = bodies[0];
    sun.vx = -px / kSolarMass;
    sun.vy = -py / kSolarMass;
    sun.vz = -pz / kSolarMass;
}

double energy(const std::vector<Body>& bodies) {
    double e = 0.0;
    for (std::size_t i = 0; i < bodies.size(); ++i) {
        const Body& b = bodies[i];
        e += 0.5 * b.mass * (b.vx * b.vx + b.vy * b.vy + b.vz * b.vz);
        for (std::size_t j = i + 1; j < bodies.size(); ++j) {
            const Body& b2 = bodies[j];
            const double dx = b.x - b2.x;
            const double dy = b.y - b2.y;
            const double dz = b.z - b2.z;
            e -= b.mass * b2.mass / std::sqrt(dx * dx + dy * dy + dz * dz);
        }
    }
    return e;
}

void advance(std::vector<Body>& bodies, double dt) {
    for (std::size_t i = 0; i < bodies.size(); ++i) {
        Body& b = bodies[i];
        for (std::size_t j = i + 1; j < bodies.size(); ++j) {
            Body& b2 = bodies[j];
            const double dx = b.x - b2.x;
            const double dy = b.y - b2.y;
            const double dz = b.z - b2.z;
            const double d2 = dx * dx + dy * dy + dz * dz;
            const double mag = dt / (d2 * std::sqrt(d2));
            b.vx -= dx * b2.mass * mag;
            b.vy -= dy * b2.mass * mag;
            b.vz -= dz * b2.mass * mag;
            b2.vx += dx * b.mass * mag;
            b2.vy += dy * b.mass * mag;
            b2.vz += dz * b.mass * mag;
        }
    }
    for (Body& b : bodies) {
        b.x += dt * b.vx;
        b.y += dt * b.vy;
        b.z += dt * b.vz;
    }
}

}  // namespace

int main() {
    std::vector<Body> bodies = make_system();
    offset_momentum(bodies);
    std::printf("%.9f\n", energy(bodies));
    for (int step = 0; step < kSteps; ++step) {
        advance(bodies, 0.01);
    }
    std::printf("%.9f\n", energy(bodies));
}
