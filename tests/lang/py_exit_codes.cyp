# What a caught SystemExit knows
import sys, asyncio
from concurrent.futures import ThreadPoolExecutor
class Quit(SystemExit): pass
def shout(): print("main")
def give(k):
    if k == 0: sys.exit()
    if k == 1: sys.exit(None)
    if k == 2: sys.exit(0)
    if k == 3: sys.exit(3)
    if k == 4: sys.exit(-1)
    if k == 5: sys.exit("text")
    if k == 6: sys.exit("")
    if k == 7: sys.exit(True)
    if k == 8: sys.exit(2.5)
    if k == 9: sys.exit(shout())
    if k == 10: raise SystemExit
    if k == 11: raise SystemExit(5)
    if k == 12: raise SystemExit("why")
    if k == 13: raise SystemExit(None)
    if k == 14: raise Quit(6)
    if k == 15: raise Quit
    if k == 16: exit(4)
    if k == 17: quit("bye")
    if k == 18: exit()
for k in range(19):
    try: give(k)
    except SystemExit as e: print(k, repr(e), f"[{e}]", e.code, e.code is None, e.code == 5, e.code == "text", not e.code, type(e).__name__)
try: sys.exit(5)
except SystemExit as e:
    total = 1
    total += e.code
    codes = [e.code]
    if isinstance(e.code, int): print("a number", e.code + 1)
    if isinstance(e.code, str): print("never")
    print(total, codes, f"{e.code:03d}", "%d %5.1f" % (e.code, e.code), e.code or 1, int(e.code), str(e.code), e.code in (5, 6), e.code != 0)
def status(a) -> int:
    try: sys.exit(a)
    except SystemExit as e: return e.code
print(status(3) + 1, status(0))
try:
    try: sys.exit(9)
    except SystemExit as e: sys.exit(e.code)
except SystemExit as f: print("again", f.code)
try:
    try: sys.exit("first")
    finally: sys.exit("second")
except SystemExit as f: print(f)
with ThreadPoolExecutor() as p:
    r = p.submit(give, 3)
    try: r.result()
    except SystemExit as e: print("from a pool", e.code)
async def task():
    await asyncio.sleep(0.01)
    sys.exit(7)
async def wait():
    t = asyncio.create_task(task())
    try: await asyncio.sleep(5)
    finally: print("the task has ended", t.done(), t.exception() is None)
    print("never")
try: asyncio.run(wait())
except SystemExit as e: print("from a task", e.code)
asyncio.run(asyncio.sleep(0))
