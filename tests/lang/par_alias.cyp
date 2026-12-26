def main():
    xs = [1, 2, 3, 4]
    ys = xs
    zs = [0] * 4
    parallel for i in range(4): zs[i] = xs[3 - i] + ys[0]
    print(zs)
    try:
        parallel for i in range(4): xs[i] = ys[3 - i]
    except RuntimeError as e: print(e)
    print(xs)
