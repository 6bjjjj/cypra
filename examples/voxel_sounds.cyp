# Ten sounds for a world of blocks, made by calculation. `cypra run voxel_sounds.cyp folder` writes them as WAV files; a game imports the functions:
#
#     import voxel_sounds, pygame
#     steps = [pygame.mixer.Sound(array=voxel_sounds.step_grass(k)) for k in range(4)]
#
# `k` chooses a variant: a game should have about four of each step and choose one at random, with a pitch between 0.9 and 1.1.
# water() and wind() are meant to be repeated without end: play(-1).

import synth, sys, os
from synth import noise, sine, tone, bandpass, lowpass, highpass, fade, mix, add, normalize, silence, envelope, tremolo, loop, gain
from random import Random

type Samples = list[f32]

# Many short grains of noise: blades of grass, corns of sand, splinters
def grains(r: Random, count: int, seconds: float, low: float, high: float, half: float, early: float = 1.0) -> Samples:
    out = silence(seconds)
    for _ in range(count):
        at = r.random() ** early * max(seconds - 0.03, 0.0)
        g = fade(bandpass(noise(0.03, r.randrange(1 << 30)), r.uniform(low, high), 1.5), 0.001, half)
        out = add(out, g, at, r.uniform(0.3, 1.0))
    return out

def step_grass(k: int = 0) -> Samples:
    r = Random(100 + k)
    brush = fade(bandpass(noise(0.17, 200 + k), r.uniform(2200, 3000), 0.6), 0.018, 0.035)
    thump = fade(sine(r.uniform(95, 115), 0.09, to=60), 0.004, 0.02)
    return normalize(mix(gain(grains(r, 12, 0.15, 1800, 5200, 0.004), 0.9), gain(brush, 0.7), gain(thump, 0.35)), 0.55)
def step_stone(k: int = 0) -> Samples:
    r = Random(300 + k)
    f = r.uniform(780, 960)
    tap = mix(fade(sine(f, 0.06), 0.0005, 0.006), gain(fade(sine(f * 2.32, 0.05), 0.0005, 0.004), 0.5))
    click = fade(bandpass(noise(0.07, 400 + k), r.uniform(2300, 3200), 1.1), 0.0005, 0.007)
    return normalize(mix(gain(tap, 0.6), click, gain(grains(r, 4, 0.1, 2500, 6000, 0.003), 0.3)), 0.6)
def step_sand(k: int = 0) -> Samples:
    r = Random(500 + k)
    hiss = fade(lowpass(highpass(noise(0.24, 600 + k), 1500), 6500, to=2600), 0.03, 0.05)
    return normalize(mix(hiss, gain(grains(r, 30, 0.2, 2500, 7000, 0.002), 0.5)), 0.5)
# What the block is made of: "stone", "wood", "earth" or "glass"
def break_block(k: int = 0, kind: str = "stone") -> Samples:
    r = Random(700 + k)
    low, high, half = (1200.0, 4500.0, 0.008) if kind == "stone" else (350.0, 1400.0, 0.012) if kind == "wood" else (250.0, 1600.0, 0.01) if kind == "earth" else (3500.0, 9000.0, 0.02)
    crunch = fade(bandpass(noise(0.3, 800 + k), (low + high) / 3, 0.6, to=low), 0.002, 0.045)
    pieces = grains(r, 26, 0.38, low, high, half, 1.8)
    knock = fade(sine(160 if kind != "glass" else 2600, 0.12, to=70 if kind != "glass" else 2300), 0.001, 0.025)
    return normalize(mix(crunch, gain(pieces, 1.1), gain(knock, 0.5)), 0.8)
def place_block(k: int = 0, kind: str = "stone") -> Samples:
    r = Random(900 + k)
    f = (210.0 if kind == "stone" else 165.0 if kind == "wood" else 110.0) * r.uniform(0.94, 1.06)
    body = mix(fade(sine(f, 0.16, to=f * 0.7), 0.001, 0.022), gain(fade(sine(f * 2.7, 0.08), 0.001, 0.01), 0.4))
    click = fade(bandpass(noise(0.05, 1000 + k), 1900 if kind == "stone" else 900, 0.9), 0.0005, 0.006)
    return normalize(mix(body, gain(click, 0.8)), 0.7)
# Four seconds of a brook: bubbles, each a short tone that rises, over a soft rushing
def water(k: int = 0) -> Samples:
    r = Random(1100 + k)
    rush = loop(lowpass(noise(4.5, 1200 + k, "pink"), 900), 0.5)
    out = gain(tremolo(rush, 0.5, 0.35), 0.5)
    for _ in range(150):
        f, s = r.uniform(350, 1500), r.uniform(0.03, 0.09)
        out = add(out, fade(sine(f, s, to=f * r.uniform(1.15, 1.7)), 0.004, s / 4), r.random() * 4.0, r.uniform(0.05, 0.28), wrap=True)
    return normalize(out, 0.5)
# Eight seconds: noise through a hole whose size changes, twice per round
def wind(k: int = 0) -> Samples:
    n = noise(9.0, 1300 + k, "pink")
    out = silence(9.0)
    for f, rate, seed in [(260.0, 0.25, 1), (430.0, 0.375, 2), (690.0, 0.125, 3)]:
        out = mix(out, tremolo(bandpass(n if seed == 1 else noise(9.0, 1300 + k + seed, "pink"), f, 2.5), rate, 0.85))
    return normalize(loop(out, 1.0), 0.45)
def click(k: int = 0) -> Samples:
    return normalize(mix(fade(sine(1250, 0.035), 0.0008, 0.005), gain(fade(sine(2500, 0.02), 0.0005, 0.003), 0.35), gain(fade(bandpass(noise(0.01, 5), 4000), 0.0005, 0.002), 0.25)), 0.45)
def jump(k: int = 0) -> Samples:
    r = Random(1500 + k)
    f = r.uniform(170, 190)
    breath = fade(bandpass(noise(0.16, 1600 + k), 900, 0.8, to=2000), 0.02, 0.04)
    voice = envelope(lowpass(tone("triangle", f, 0.13, to=f * 1.75), 1400), 0.015, 0.03, 0.6, 0.07)
    return normalize(mix(gain(voice, 0.7), gain(breath, 0.5)), 0.5)
# Something woolly: a buzzing voice through the resonances of a throat, trembling
def animal(k: int = 0) -> Samples:
    r = Random(1700 + k)
    f, s = r.uniform(250, 330), r.uniform(0.6, 0.85)
    voice = mix(tone("saw", f, s, to=f * 0.86, vibrato=(r.uniform(7, 9), 0.035)), gain(noise(s, 1800 + k), 0.12))
    out = mix(bandpass(voice, 720, 5), gain(bandpass(voice, 1250, 6), 0.8), gain(bandpass(voice, 2700, 7), 0.45))
    return normalize(envelope(tremolo(out, r.uniform(7, 9), 0.55), 0.05, 0.12, 0.8, 0.22), 0.6)

ALL = {"step_grass": step_grass, "step_stone": step_stone, "step_sand": step_sand, "break_block": lambda k: break_block(k), "place_block": lambda k: place_block(k), "water": water, "wind": wind, "click": click, "jump": jump, "animal": animal}
def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else "sounds"
    os.makedirs(folder, exist_ok=True)
    for name, f in ALL.items():
        for k in range(1 if name in ["water", "wind", "click"] else 4):
            x = f(k)
            synth.save(os.path.join(folder, f"{name}{k}.wav"), x)
            if k == 0: print(f"{name:12} {len(x) / synth.RATE:.2f} s")
