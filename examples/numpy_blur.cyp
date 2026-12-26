# Blurs a picture and finds its edges with array slices only. Runs unchanged with Python and numpy; --time shows the seconds.
import numpy as np
import sys
import time

def picture(h, w):
    y, x = np.meshgrid(np.arange(h), np.arange(w), indexing="ij")
    img = 0.5 + 0.25 * np.sin(x / 17.0) + 0.25 * np.cos(y / 11.0)
    img[(x - w // 3) ** 2 + (y - h // 2) ** 2 < (h // 5) ** 2] = 1.0       # a bright disc
    img[h // 8:h // 4, w // 2:w - w // 8] = 0.0                            # a dark bar
    return img

def gauss(radius, sigma):
    t = np.arange(-radius, radius + 1)
    k = np.exp(-t ** 2 / (2.0 * sigma ** 2))
    return k / k.sum()

def pad(img, r):
    # repeats the pixels of the border
    h, w = img.shape
    out = np.zeros((h + 2 * r, w + 2 * r))
    out[r:r + h, r:r + w] = img
    out[:r, r:r + w] = img[0]
    out[r + h:, r:r + w] = img[-1]
    out[:, :r] = out[:, r:r + 1]
    out[:, r + w:] = out[:, r + w - 1:r + w]
    return out

def blur(img, kernel):
    # first along the rows, then along the columns
    r = len(kernel) // 2
    h, w = img.shape
    p = pad(img, r)
    rows = np.zeros((h + 2 * r, w))
    for i in range(len(kernel)):
        rows += kernel[i] * p[:, i:i + w]
    out = np.zeros((h, w))
    for i in range(len(kernel)):
        out += kernel[i] * rows[i:i + h]
    return out

def edges(img):
    p = pad(img, 1)
    gx = p[1:-1, 2:] - p[1:-1, :-2]
    gy = p[2:, 1:-1] - p[:-2, 1:-1]
    return np.sqrt(gx ** 2 + gy ** 2)

def ascii(img, h, w):
    # the mean of each tile as a character
    n, m = img.shape
    small = img[:n // h * h, :m // w * w].reshape(h, n // h, w, m // w).mean(axis=(1, 3))
    level = np.clip((small * 9.99).astype(int), 0, 9)
    return ["".join([" .:-=+*#%@"[k] for k in row]) for row in level]

def main():
    img = picture(720, 1280)
    noisy = img + np.random.default_rng(5).normal(0.0, 0.2, img.shape)
    start = time.perf_counter()
    soft = blur(noisy, gauss(6, 2.5))
    e = edges(soft)
    elapsed = time.perf_counter() - start
    for line in ascii(soft, 18, 64): print(line)
    print("noise before and after:", np.round((noisy - img).std(), 4), np.round((soft - blur(img, gauss(6, 2.5))).std(), 4))
    print("strong edges:", (e > 0.15).sum(), "of", e.size, " strongest", np.round(e.max(), 5), "at", np.unravel_index(int(e.argmax()), e.shape)[0] > 0)
    small = (np.clip(soft, 0.0, 1.0) * 255).astype(np.uint8)
    print("as bytes:", small[::240, ::320], small.dtype, small.nbytes)
    if "--time" in sys.argv: print(f"{elapsed:.3f} s")
main()
