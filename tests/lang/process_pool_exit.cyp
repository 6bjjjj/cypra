import sys
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
def leave(k: int) -> int:
    if k == 0: sys.exit("text")
    if k == 1: sys.exit(7)
    if k == 2: raise SystemExit
    if k == 3: raise ValueError("no")
    return k
def main():
    with ProcessPoolExecutor(max_workers=2) as pool:
        fs = [pool.submit(leave, k) for k in range(6)]
        for f in fs:
            try: print("result", f.result())
            except SystemExit as e: print("exit", repr(e), e.code)
            except ValueError as e: print("error", e)
        print([type(f.exception()).__name__ for f in fs])
        try: print(list(pool.map(leave, [4, 5, 1, 9])))
        except SystemExit as e: print("map", e.code)
        pool.submit(leave, 1)
    print("the program goes on")
    with ProcessPoolExecutor() as pool: pool.submit(leave, 1).result()
if __name__ == "__main__": main()
