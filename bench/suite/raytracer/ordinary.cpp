// A small ray tracer: spheres, a checkered floor, shadows, mirrors, glass and anti-aliasing. The program of main.cyp in ordinary
// modern C++: a struct with operators for vectors, shapes as classes with a virtual hit() that returns std::optional, the scene as a
// vector of unique_ptr, the picture as a vector of rows. One core, 1280 x 720 pixels with 4 rays each, and a checksum of the bytes.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <iostream>
#include <memory>
#include <numbers>
#include <optional>
#include <utility>
#include <vector>

struct Vec {
    double x, y, z;
    Vec operator+(const Vec& o) const { return {x + o.x, y + o.y, z + o.z}; }
    Vec operator-(const Vec& o) const { return {x - o.x, y - o.y, z - o.z}; }
    Vec operator*(double k) const { return {x * k, y * k, z * k}; }
    Vec operator-() const { return {-x, -y, -z}; }
    double dot(const Vec& o) const { return x * o.x + y * o.y + z * o.z; }
    Vec tint(const Vec& o) const { return {x * o.x, y * o.y, z * o.z}; }
    double length() const { return std::sqrt(dot(*this)); }
    Vec unit() const { return *this * (1 / length()); }
    Vec reflect(const Vec& n) const { return *this - n * (2 * dot(n)); }
};

struct Material {
    Vec color;
    double shine = 0.0;
    double mirror = 0.0;
    double glass = 0.0;                                // refraction index, 0 for opaque
};

struct Hit {
    double t;
    Vec point;
    Vec normal;
    Material material;
};

// Anything a ray can meet. hit() gives the nearest point in front of the origin; d has length 1.
class Shape {
public:
    virtual ~Shape() = default;
    virtual std::optional<Hit> hit(const Vec& origin, const Vec& d) const = 0;
};

class Sphere : public Shape {
public:
    Sphere(Vec center, double radius, Material material) : center(center), radius(radius), material(material) {}

    std::optional<Hit> hit(const Vec& origin, const Vec& d) const override {
        Vec oc = origin - center;
        double b = oc.dot(d);
        double c = oc.dot(oc) - radius * radius;
        double disc = b * b - c;
        if (disc < 0) return std::nullopt;
        double root = std::sqrt(disc);
        for (double t : {-b - root, -b + root}) {
            if (t > 1e-6) {
                Vec p = origin + d * t;
                return Hit{t, p, (p - center) * (1 / radius), material};
            }
        }
        return std::nullopt;
    }

private:
    Vec center;
    double radius;
    Material material;
};

class Floor : public Shape {
public:
    Floor(double height, Material light, Material dark) : height(height), light(light), dark(dark) {}

    std::optional<Hit> hit(const Vec& origin, const Vec& d) const override {
        if (std::abs(d.y) < 1e-9) return std::nullopt;
        double t = (height - origin.y) / d.y;
        if (t < 1e-6) return std::nullopt;
        Vec p = origin + d * t;
        if (std::abs(p.x) > 20 || std::abs(p.z) > 40) return std::nullopt;
        long long squares = static_cast<long long>(std::floor(p.x)) + static_cast<long long>(std::floor(p.z));
        bool odd = std::abs(squares % 2) == 1;
        return Hit{t, p, Vec{0, 1, 0}, odd ? dark : light};
    }

private:
    double height;
    Material light;
    Material dark;
};

const Vec BLACK{0, 0, 0};
const Vec WHITE{1, 1, 1};
const std::vector<std::pair<Vec, double>> LIGHTS = {{Vec{-6, 9, -4}, 0.8}, {Vec{7, 5, -6}, 0.35}};

class Scene {
public:
    explicit Scene(std::vector<std::unique_ptr<Shape>> shapes) : shapes(std::move(shapes)) {}

    std::optional<Hit> nearest(const Vec& origin, const Vec& d) const {
        std::optional<Hit> best;
        for (const auto& s : shapes) {
            std::optional<Hit> h = s->hit(origin, d);
            if (h && (!best || h->t < best->t)) best = h;
        }
        return best;
    }

    Vec sky(const Vec& d) const {
        double k = 0.5 * (d.y + 1);
        return WHITE * (1 - k) + Vec{0.4, 0.6, 1.0} * k;
    }

    // The colour seen from origin in direction d. Mirrors and glass follow the ray up to 5 times.
    Vec trace(const Vec& origin, const Vec& d, int depth = 0) const {
        std::optional<Hit> h = nearest(origin, d);
        if (!h) return sky(d);
        const Material& m = h->material;
        const Vec& n = h->normal;
        Vec color = m.color * 0.12;
        for (const auto& [pos, power] : LIGHTS) {
            Vec to_light = pos - h->point;
            double dist = to_light.length();
            Vec l = to_light * (1 / dist);
            double facing = n.dot(l);
            if (facing <= 0) continue;
            std::optional<Hit> block = nearest(h->point + n * 1e-4, l);
            if (block && block->t < dist && block->material.glass == 0) continue;
            color = color + m.color * (facing * power);
            if (m.shine > 0) {
                double spec = std::max(0.0, (-l).reflect(n).dot(-d));
                color = color + WHITE * (std::pow(spec, m.shine) * power);
            }
        }
        if (depth < 5) {
            if (m.mirror > 0) {
                Vec r = trace(h->point + n * 1e-4, d.reflect(n), depth + 1);
                color = color * (1 - m.mirror) + r * m.mirror;
            }
            if (m.glass > 0) color = color * 0.1 + refract(*h, d, depth).tint(m.color) * 0.9;
        }
        return color;
    }

    // Snell's law, or a reflection where the light cannot leave the glass
    Vec refract(const Hit& h, const Vec& d, int depth) const {
        bool entering = d.dot(h.normal) < 0;
        Vec n = entering ? h.normal : -h.normal;
        double eta = entering ? 1 / h.material.glass : h.material.glass;
        double cos = -d.dot(n);
        double k = 1 - eta * eta * (1 - cos * cos);
        if (k < 0) return trace(h.point + n * 1e-4, d.reflect(n), depth + 1);
        Vec t = d * eta + n * (eta * cos - std::sqrt(k));
        return trace(h.point - n * 1e-4, t.unit(), depth + 1);
    }

private:
    std::vector<std::unique_ptr<Shape>> shapes;
};

Scene build_scene() {
    std::vector<std::unique_ptr<Shape>> shapes;
    shapes.push_back(std::make_unique<Floor>(-1, Material{Vec{0.9, 0.9, 0.85}}, Material{Vec{0.25, 0.3, 0.35}, 0.0, 0.15}));
    shapes.push_back(std::make_unique<Sphere>(Vec{0, 0, 6}, 1, Material{Vec{0.9, 0.2, 0.2}, 50.0, 0.2}));
    shapes.push_back(std::make_unique<Sphere>(Vec{-2.2, 0.2, 7}, 1.2, Material{Vec{0.9, 0.9, 0.9}, 200.0, 0.8}));
    shapes.push_back(std::make_unique<Sphere>(Vec{1.6, -0.3, 4.2}, 0.7, Material{Vec{0.95, 1, 0.95}, 100.0, 0.0, 1.5}));
    for (int i = 0; i < 8; i++) {
        double a = i * std::numbers::pi / 4;
        Vec hue{0.5 + 0.5 * std::cos(a), 0.5 + 0.5 * std::cos(a + 2.1), 0.5 + 0.5 * std::cos(a + 4.2)};
        shapes.push_back(std::make_unique<Sphere>(Vec{3.2 * std::cos(a), -0.75, 6 + 3.2 * std::sin(a)}, 0.25, Material{hue, 20.0}));
    }
    return Scene(std::move(shapes));
}

std::vector<Vec> render_row(const Scene& scene, int y, int width, int height, int samples) {
    const Vec eye{0, 0.8, -1};
    std::vector<Vec> row;
    for (int x = 0; x < width; x++) {
        Vec c = BLACK;
        for (int i = 0; i < samples; i++) {
            double u = (x + (i % 2) * 0.5 + 0.25 - width / 2.0) / width * 1.6;
            double v = (height / 2.0 - y - (i / 2) * 0.5 - 0.25) / width * 1.6;
            c = c + scene.trace(eye, Vec{u, v - 0.05, 1}.unit());
        }
        row.push_back(c * (1.0 / samples));
    }
    return row;
}

std::vector<std::vector<Vec>> render(const Scene& scene, int width, int height, int samples = 4) {
    std::vector<std::vector<Vec>> pixels;
    for (int y = 0; y < height; y++) pixels.push_back(render_row(scene, y, width, height, samples));
    return pixels;
}

uint8_t to_byte(double x) { return static_cast<uint8_t>(255 * std::pow(std::min(1.0, std::max(0.0, x)), 1 / 2.2) + 0.5); }

int main() {
    const int width = 1280;
    const int height = width * 9 / 16;
    std::vector<std::vector<Vec>> pixels = render(build_scene(), width, height);
    long long total = 0;
    long long digest = 0;
    for (const auto& row : pixels) {
        for (const Vec& c : row) {
            for (double v : {c.x, c.y, c.z}) {
                int b = to_byte(v);
                total += b;
                digest = (digest * 31 + b) % 1000000007;
            }
        }
    }
    std::cout << width << " x " << height << " pixels, 4 rays each\n";
    std::cout << "sum of the bytes " << total << ", digest " << digest << '\n';
}
