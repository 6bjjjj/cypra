# Draws the Mandelbrot set in the terminal, computed on all CPU cores.
def escape_time(cx: float, cy: float, limit: int) -> int:
    x = y = 0.0
    for i in range(limit):
        x2 = x * x
        y2 = y * y
        if x2 + y2 > 4.0:
            return i
        y = 2.0 * x * y + cy
        x = x2 - y2 + cx
    return limit


def main():
    width = 78
    height = 30
    shades = " .:-=+*#%@"
    rows = parallel [
        "".join(shades[escape_time(-2.2 + 3.2 * x / width, -1.2 + 2.4 * y / height, 200) * 9 // 200] for x in range(width))
        for y in range(height)
    ]
    print("\n".join(rows))
