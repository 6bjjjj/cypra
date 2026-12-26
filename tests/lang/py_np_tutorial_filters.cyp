import numpy as np

def convolve2d(image, kernel):
    kernel = np.flipud(np.fliplr(kernel))
    output = np.zeros_like(image)
    kh, kw = kernel.shape
    padded = np.zeros((image.shape[0] + kh - 1, image.shape[1] + kw - 1))
    padded[kh // 2:-(kh // 2), kw // 2:-(kw // 2)] = image
    for y in range(image.shape[0]):
        for x in range(image.shape[1]):
            output[y, x] = (kernel * padded[y:y + kh, x:x + kw]).sum()
    return output

def gaussian_kernel(size, sigma=1):
    size = int(size) // 2
    x, y = np.mgrid[-size:size + 1, -size:size + 1]
    normal = 1 / (2.0 * np.pi * sigma ** 2)
    g = np.exp(-((x ** 2 + y ** 2) / (2.0 * sigma ** 2))) * normal
    return g

np.random.seed(3)
img = np.zeros((12, 12))
img[3:9, 3:9] = 1.0
img += np.random.rand(12, 12) * 0.1
Kx = np.array([[-1, 0, 1], [-2, 0, 2], [-1, 0, 1]], np.float32)
Ky = np.array([[1, 2, 1], [0, 0, 0], [-1, -2, -1]], np.float32)
Ix = convolve2d(img, Kx)
Iy = convolve2d(img, Ky)
G = np.hypot(Ix, Iy)
G = G / G.max() * 255
theta = np.arctan2(Iy, Ix)
print(G.astype(int)[4], np.round(theta[2, :4], 4))
print(np.round(convolve2d(img, gaussian_kernel(5, 1.4))[5], 4))
box = np.ones((3, 3)) / 9
print(np.round(convolve2d(img, box).mean(), 6))
thresh = np.where(img > img.mean(), 255, 0).astype(np.uint8)
print(thresh[2:5], thresh.dtype)
rgb = np.random.randint(0, 256, (4, 5, 3))
gray = np.dot(rgb[..., :3], [0.2989, 0.5870, 0.1140])
print(np.round(gray, 2))
gray2 = 0.2989 * rgb[:, :, 0] + 0.5870 * rgb[:, :, 1] + 0.1140 * rgb[:, :, 2]
print(np.allclose(gray, gray2))
flipped = rgb[:, ::-1, :]
print(flipped.shape, rgb[::2, ::2].shape, np.clip(rgb.astype(float) * 1.5, 0, 255).max())
hist, bins = np.histogram(gray.flatten(), 8, [0, 256])
cdf = hist.cumsum()
print(hist, cdf, (cdf - cdf.min()) * 255 / (cdf.max() - cdf.min()))
