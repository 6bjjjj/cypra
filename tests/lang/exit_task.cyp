# sys.exit() in a task ends the whole run
import asyncio, sys
async def leave():
    await asyncio.sleep(0.01)
    sys.exit(7)
async def main():
    t = asyncio.create_task(leave())
    try: await asyncio.sleep(5)
    finally: print("main is cancelled", t.done())
asyncio.run(main())
