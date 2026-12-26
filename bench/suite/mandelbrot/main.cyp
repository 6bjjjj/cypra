# Mandelbrot set on [-1.5, 0.5] x [-1, 1], 50 iterations, eight pixels packed into each byte as in a PBM image.
# Instead of writing the image the program prints the number of points inside and a checksum of the bytes.
SIZE = 3500
MAX_ITER = 50


def mandelbrot(size):
    inside = 0
    checksum = 0
    for y in range(size):
        ci = 2.0 * y / size - 1.0
        bits = 0
        nbits = 0
        for x in range(size):
            cr = 2.0 * x / size - 1.5
            zr = zi = tr = ti = 0.0
            for _ in range(MAX_ITER):
                zi = 2.0 * zr * zi + ci
                zr = tr - ti + cr
                tr = zr * zr
                ti = zi * zi
                if tr + ti > 4.0:
                    break
            bits <<= 1
            if tr + ti <= 4.0:
                bits |= 1
                inside += 1
            nbits += 1
            if nbits == 8 or x == size - 1:
                bits <<= 8 - nbits
                checksum = (checksum * 31 + bits) & 0xFFFFFFFF
                bits = 0
                nbits = 0
    return inside, checksum


def main():
    inside, checksum = mandelbrot(SIZE)
    print(f"{SIZE}x{SIZE}: {inside} points inside")
    print(f"checksum {checksum}")


if __name__ == "__main__":
    main()
