import asyncio, time
async def f(x):
    await asyncio.sleep(0.01)
    return x * 2
async def say(name, t):
    for i in range(2):
        await asyncio.sleep(t)
        print(name, i)
async def fail():
    await asyncio.sleep(0.01)
    raise ValueError("failed")
async def forever():
    try:
        while True: await asyncio.sleep(0.01)
    except asyncio.CancelledError:
        print("cancelled")
        raise
async def numbers(n):
    for i in range(n):
        await asyncio.sleep(0)
        yield i
class Res:
    async def __aenter__(self):
        await asyncio.sleep(0)
        print("open")
        return self
    async def __aexit__(self, a, b, c):
        print("close")
async def producer(q):
    for i in range(3):
        await q.put(i)
        await asyncio.sleep(0.001)
    await q.put(-1)
async def consumer(q):
    out = []
    while True:
        x = await q.get()
        if x < 0: return out
        out.append(x)
async def main():
    print(await f(2), await asyncio.gather(f(1), f(2)), await asyncio.gather(*[f(i) for i in range(4)]))
    t = asyncio.create_task(f(10))
    print(t.done(), await t, t.done(), t.result())
    await asyncio.gather(say("a", 0.01), say("b", 0.015))
    try: await fail()
    except ValueError as e: print("caught", e)
    try: await asyncio.wait_for(asyncio.sleep(5), timeout=0.02)
    except asyncio.TimeoutError: print("timeout")
    print(await asyncio.wait_for(f(5), timeout=1))
    c = asyncio.create_task(forever())
    await asyncio.sleep(0.03)
    c.cancel()
    try: await c
    except asyncio.CancelledError: print("main sees it", c.cancelled())
    async for i in numbers(3): print(i, end=" ")
    print([i async for i in numbers(3)])
    async with Res() as r: print("inside")
    q = asyncio.Queue()
    _, got = await asyncio.gather(producer(q), consumer(q))
    print(got)
    sem = asyncio.Semaphore(2)
    async def limited(i):
        async with sem:
            await asyncio.sleep(0.01)
            return i
    s = time.perf_counter()
    print(await asyncio.gather(*(limited(i) for i in range(4))), 0.015 < time.perf_counter() - s < 0.3)
    async def later(t, x):
        await asyncio.sleep(t)
        return x
    for x in asyncio.as_completed([later(0.04, 1), later(0.01, 2)]): print(await x, end=" ")
    print()
    ev = asyncio.Event()
    async def waits():
        await ev.wait()
        return "seen"
    w = asyncio.create_task(waits())
    await asyncio.sleep(0)
    ev.set()
    print(await w)
    done, pending = await asyncio.wait([asyncio.create_task(f(1)), asyncio.create_task(asyncio.sleep(3, 9))], return_when=asyncio.FIRST_COMPLETED)
    print(len(done), len(pending))
    try:
        async with asyncio.timeout(0.02): await asyncio.sleep(3)
    except TimeoutError: print("timed out")
    async with asyncio.TaskGroup() as tg:
        a, b = tg.create_task(f(6)), tg.create_task(f(7))
    print(a.result() + b.result(), await asyncio.to_thread(max, 3, 4), asyncio.get_running_loop().time() > 0)
    return "end"
print(asyncio.run(main()))
