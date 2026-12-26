# the method of mandelbrot_tuned, the rows on all cores
import sys
from hashlib import md5
from mandelbrot_tuned import row

def main():
    size = (int(sys.argv[1]) + 7) // 8 * 8
    image = md5()
    for part in parallel [row(y, size) for y in range(size)]: image.update(part)
    print(f"P4\n{size} {size}\n{image.hexdigest()}")
