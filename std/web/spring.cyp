# A spring as a CSS easing. Motion libraries for React work the movement of a spring out in the browser, frame by frame. Here it is worked out once on the
# server and written as `linear(...)`, which the browser runs by itself: no JavaScript, and nothing to do on the main thread.
#
#     ease, ms = spring(stiffness=170, damping=18)
#     # transition: transform 620ms linear(0, 0.0612, ..., 1)
import math

# Where a spring is at time t: 0 at the start, 1 at rest
def _at(t: float, w: float, zeta: float) -> float:
    if zeta < 1.0:
        wd = w * math.sqrt(1.0 - zeta * zeta)
        return 1.0 - math.exp(-zeta * w * t) * (math.cos(wd * t) + zeta * w / wd * math.sin(wd * t))
    if zeta == 1.0: return 1.0 - math.exp(-w * t) * (1.0 + w * t)
    root = w * math.sqrt(zeta * zeta - 1.0)
    a = -zeta * w + root
    b = -zeta * w - root
    return 1.0 + (b * math.exp(a * t) - a * math.exp(b * t)) / (a - b)

# How long until it stays within 1/1000 of rest, in seconds
def _settles(w: float, zeta: float) -> float:
    step = 1.0 / 120.0
    t = step
    quiet = 0
    while t < 10.0:
        quiet = quiet + 1 if abs(_at(t, w, zeta) - 1.0) < 0.001 else 0
        if quiet >= 12: return t - 11.0 * step
        t += step
    return 10.0

# The easing and the duration in milliseconds. stiffness, damping and mass mean what they mean in the motion libraries of React.
def spring(stiffness: float = 170.0, damping: float = 26.0, mass: float = 1.0, points: int = 40) -> (str, int):
    if not (stiffness > 0.0 and damping > 0.0 and mass > 0.0): raise ValueError("a spring needs a stiffness, a damping and a mass above 0")
    w = math.sqrt(stiffness / mass)
    zeta = damping / (2.0 * math.sqrt(stiffness * mass))
    end = _settles(w, zeta)
    n = max(8, min(points, 100))
    stops = ["0"]
    for i in range(1, n):
        stops.append(f"{_at(end * i / n, w, zeta):.4g}")
    stops.append("1")
    return f"linear({','.join(stops)})", max(1, round(end * 1000.0))
