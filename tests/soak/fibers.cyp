# The modules threading, queue and asyncio: threads that come and go, locks, timers, tasks that are cancelled.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

import threading, queue, asyncio
def use_threads() -> int:
    q: queue.Queue[str] = queue.Queue(5)
    lock = threading.Lock()
    done: list[int] = []
    def put(k: int):
        for i in range(20): q.put(f"thing {k} {i} with a longer text")
    def take():
        while True:
            s = q.get()
            if s == "stop": return
            with lock: done.append(len(s))
    ps = [threading.Thread(target=put, args=(k,)) for k in range(5)]
    cs = [threading.Thread(target=take) for _ in range(3)]
    for t in ps + cs: t.start()
    for t in ps: t.join()
    for _ in cs: q.put("stop")
    for t in cs: t.join()
    late = threading.Timer(100.0, print, args=("WRONG",))
    late.start()
    late.cancel()
    late.join()
    return len(done)
async def step(k: int) -> int:
    await asyncio.sleep(0.001 * (k % 3))
    return k
async def never():
    try: await asyncio.sleep(1000.0)
    finally: pass
async def tasks() -> int:
    n = sum(await asyncio.gather(*[step(i) for i in range(20)]))
    ts = [asyncio.create_task(never()) for _ in range(5)]
    await asyncio.sleep(0)
    for t in ts: t.cancel()
    for t in ts:
        try: await t
        except asyncio.CancelledError: n += 1
    try: await asyncio.wait_for(never(), 0.001)
    except asyncio.TimeoutError: n += 1
    return n
def main():
    rounds = 0
    while go():
        if use_threads() != 100: print("WRONG")
        if asyncio.run(tasks()) != 196: print("WRONG")
        rounds += 1
    print("rounds", rounds)
