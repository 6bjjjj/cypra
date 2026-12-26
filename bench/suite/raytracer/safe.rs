//! A small ray tracer: spheres, a checkered floor, shadows, mirrors, glass and anti-aliasing. The program of main.cyp in safe
//! Rust: a Copy struct with operators for vectors, shapes behind a trait object (`Box<dyn Shape>`) with a hit() that returns an
//! Option, the picture as a Vec of rows. One core, 1280 x 720 pixels with 4 rays each, and a checksum of the bytes.
use std::f64::consts::PI;
use std::ops::{Add, Mul, Neg, Sub};

#[derive(Clone, Copy, Debug, PartialEq)]
struct Vec3 {
    x: f64,
    y: f64,
    z: f64,
}

const fn vec3(x: f64, y: f64, z: f64) -> Vec3 {
    Vec3 { x, y, z }
}

impl Add for Vec3 {
    type Output = Vec3;
    fn add(self, o: Vec3) -> Vec3 {
        vec3(self.x + o.x, self.y + o.y, self.z + o.z)
    }
}

impl Sub for Vec3 {
    type Output = Vec3;
    fn sub(self, o: Vec3) -> Vec3 {
        vec3(self.x - o.x, self.y - o.y, self.z - o.z)
    }
}

impl Mul<f64> for Vec3 {
    type Output = Vec3;
    fn mul(self, k: f64) -> Vec3 {
        vec3(self.x * k, self.y * k, self.z * k)
    }
}

impl Neg for Vec3 {
    type Output = Vec3;
    fn neg(self) -> Vec3 {
        vec3(-self.x, -self.y, -self.z)
    }
}

impl Vec3 {
    fn dot(self, o: Vec3) -> f64 {
        self.x * o.x + self.y * o.y + self.z * o.z
    }
    fn tint(self, o: Vec3) -> Vec3 {
        vec3(self.x * o.x, self.y * o.y, self.z * o.z)
    }
    fn length(self) -> f64 {
        self.dot(self).sqrt()
    }
    fn unit(self) -> Vec3 {
        self * (1.0 / self.length())
    }
    fn reflect(self, n: Vec3) -> Vec3 {
        self - n * (2.0 * self.dot(n))
    }
}

#[derive(Clone, Copy, Debug)]
struct Material {
    color: Vec3,
    shine: f64,
    mirror: f64,
    glass: f64, // refraction index, 0 for opaque
}

impl Material {
    fn new(color: Vec3) -> Material {
        Material { color, shine: 0.0, mirror: 0.0, glass: 0.0 }
    }
}

#[derive(Clone, Copy, Debug)]
struct Hit {
    t: f64,
    point: Vec3,
    normal: Vec3,
    material: Material,
}

/// Anything a ray can meet. hit() gives the nearest point in front of the origin; d has length 1.
trait Shape {
    fn hit(&self, origin: Vec3, d: Vec3) -> Option<Hit>;
}

struct Sphere {
    center: Vec3,
    radius: f64,
    material: Material,
}

impl Shape for Sphere {
    fn hit(&self, origin: Vec3, d: Vec3) -> Option<Hit> {
        let oc = origin - self.center;
        let b = oc.dot(d);
        let c = oc.dot(oc) - self.radius * self.radius;
        let disc = b * b - c;
        if disc < 0.0 {
            return None;
        }
        let root = disc.sqrt();
        [-b - root, -b + root].into_iter().find(|&t| t > 1e-6).map(|t| {
            let p = origin + d * t;
            Hit { t, point: p, normal: (p - self.center) * (1.0 / self.radius), material: self.material }
        })
    }
}

struct Floor {
    height: f64,
    light: Material,
    dark: Material,
}

impl Shape for Floor {
    fn hit(&self, origin: Vec3, d: Vec3) -> Option<Hit> {
        if d.y.abs() < 1e-9 {
            return None;
        }
        let t = (self.height - origin.y) / d.y;
        if t < 1e-6 {
            return None;
        }
        let p = origin + d * t;
        if p.x.abs() > 20.0 || p.z.abs() > 40.0 {
            return None;
        }
        let odd = (p.x.floor() as i64 + p.z.floor() as i64).rem_euclid(2) == 1;
        Some(Hit { t, point: p, normal: vec3(0.0, 1.0, 0.0), material: if odd { self.dark } else { self.light } })
    }
}

const BLACK: Vec3 = vec3(0.0, 0.0, 0.0);
const WHITE: Vec3 = vec3(1.0, 1.0, 1.0);
const LIGHTS: [(Vec3, f64); 2] = [(vec3(-6.0, 9.0, -4.0), 0.8), (vec3(7.0, 5.0, -6.0), 0.35)];

struct Scene {
    shapes: Vec<Box<dyn Shape>>,
}

impl Scene {
    fn nearest(&self, origin: Vec3, d: Vec3) -> Option<Hit> {
        let mut best: Option<Hit> = None;
        for s in &self.shapes {
            if let Some(h) = s.hit(origin, d) {
                if best.map_or(true, |b| h.t < b.t) {
                    best = Some(h);
                }
            }
        }
        best
    }

    fn sky(&self, d: Vec3) -> Vec3 {
        let k = 0.5 * (d.y + 1.0);
        WHITE * (1.0 - k) + vec3(0.4, 0.6, 1.0) * k
    }

    /// The colour seen from origin in direction d. Mirrors and glass follow the ray up to 5 times.
    fn trace(&self, origin: Vec3, d: Vec3, depth: u32) -> Vec3 {
        let Some(h) = self.nearest(origin, d) else {
            return self.sky(d);
        };
        let m = h.material;
        let n = h.normal;
        let mut color = m.color * 0.12;
        for (pos, power) in LIGHTS {
            let to_light = pos - h.point;
            let dist = to_light.length();
            let l = to_light * (1.0 / dist);
            let facing = n.dot(l);
            if facing <= 0.0 {
                continue;
            }
            if let Some(block) = self.nearest(h.point + n * 1e-4, l) {
                if block.t < dist && block.material.glass == 0.0 {
                    continue;
                }
            }
            color = color + m.color * (facing * power);
            if m.shine > 0.0 {
                let spec = 0.0f64.max((-l).reflect(n).dot(-d));
                color = color + WHITE * (spec.powf(m.shine) * power);
            }
        }
        if depth < 5 {
            if m.mirror > 0.0 {
                let r = self.trace(h.point + n * 1e-4, d.reflect(n), depth + 1);
                color = color * (1.0 - m.mirror) + r * m.mirror;
            }
            if m.glass > 0.0 {
                color = color * 0.1 + self.refract(&h, d, depth).tint(m.color) * 0.9;
            }
        }
        color
    }

    /// Snell's law, or a reflection where the light cannot leave the glass
    fn refract(&self, h: &Hit, d: Vec3, depth: u32) -> Vec3 {
        let (n, eta) = if d.dot(h.normal) < 0.0 { (h.normal, 1.0 / h.material.glass) } else { (-h.normal, h.material.glass) };
        let cos = -d.dot(n);
        let k = 1.0 - eta * eta * (1.0 - cos * cos);
        if k < 0.0 {
            return self.trace(h.point + n * 1e-4, d.reflect(n), depth + 1);
        }
        let t = d * eta + n * (eta * cos - k.sqrt());
        self.trace(h.point - n * 1e-4, t.unit(), depth + 1)
    }
}

fn build_scene() -> Scene {
    let mut shapes: Vec<Box<dyn Shape>> = vec![
        Box::new(Floor {
            height: -1.0,
            light: Material::new(vec3(0.9, 0.9, 0.85)),
            dark: Material { mirror: 0.15, ..Material::new(vec3(0.25, 0.3, 0.35)) },
        }),
        Box::new(Sphere { center: vec3(0.0, 0.0, 6.0), radius: 1.0, material: Material { shine: 50.0, mirror: 0.2, ..Material::new(vec3(0.9, 0.2, 0.2)) } }),
        Box::new(Sphere { center: vec3(-2.2, 0.2, 7.0), radius: 1.2, material: Material { shine: 200.0, mirror: 0.8, ..Material::new(vec3(0.9, 0.9, 0.9)) } }),
        Box::new(Sphere { center: vec3(1.6, -0.3, 4.2), radius: 0.7, material: Material { shine: 100.0, glass: 1.5, ..Material::new(vec3(0.95, 1.0, 0.95)) } }),
    ];
    for i in 0..8 {
        let a = i as f64 * PI / 4.0;
        let hue = vec3(0.5 + 0.5 * a.cos(), 0.5 + 0.5 * (a + 2.1).cos(), 0.5 + 0.5 * (a + 4.2).cos());
        shapes.push(Box::new(Sphere {
            center: vec3(3.2 * a.cos(), -0.75, 6.0 + 3.2 * a.sin()),
            radius: 0.25,
            material: Material { shine: 20.0, ..Material::new(hue) },
        }));
    }
    Scene { shapes }
}

fn render_row(scene: &Scene, y: usize, width: usize, height: usize, samples: usize) -> Vec<Vec3> {
    let eye = vec3(0.0, 0.8, -1.0);
    (0..width)
        .map(|x| {
            let mut c = BLACK;
            for i in 0..samples {
                let u = (x as f64 + (i % 2) as f64 * 0.5 + 0.25 - width as f64 / 2.0) / width as f64 * 1.6;
                let v = (height as f64 / 2.0 - y as f64 - (i / 2) as f64 * 0.5 - 0.25) / width as f64 * 1.6;
                c = c + scene.trace(eye, vec3(u, v - 0.05, 1.0).unit(), 0);
            }
            c * (1.0 / samples as f64)
        })
        .collect()
}

fn render(scene: &Scene, width: usize, height: usize, samples: usize) -> Vec<Vec<Vec3>> {
    (0..height).map(|y| render_row(scene, y, width, height, samples)).collect()
}

fn to_byte(x: f64) -> u8 {
    (255.0 * 1.0f64.min(0.0f64.max(x)).powf(1.0 / 2.2) + 0.5) as u8
}

fn main() {
    let width = 1280;
    let height = width * 9 / 16;
    let pixels = render(&build_scene(), width, height, 4);
    let mut total: i64 = 0;
    let mut digest: i64 = 0;
    for c in pixels.iter().flatten() {
        for v in [c.x, c.y, c.z] {
            let b = to_byte(v) as i64;
            total += b;
            digest = (digest * 31 + b) % 1000000007;
        }
    }
    println!("{width} x {height} pixels, 4 rays each");
    println!("sum of the bytes {total}, digest {digest}");
}
