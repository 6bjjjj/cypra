# Channels that are asked without waiting
ch = Channel[str](4)
print(len(ch), ch.try_recv())
ch.send("a")
ch.send("b")
print(len(ch), ch.try_recv(), len(ch))
if (m := ch.try_recv()) is not None: print(m + "!")
print(ch.try_recv() is None, len(ch))

def work(jobs: Channel[int], done: Channel[(int, int)]):
    for n in jobs: done.send((n, n * n))
    done.close()

def main():
    jobs, done = Channel[int](100), Channel[(int, int)](100)
    t = spawn work(jobs, done)
    for i in range(50): jobs.send(i)
    jobs.close()
    got = []
    rounds = 0
    while len(got) < 50:
        while (r := done.try_recv()) is not None: got.append(r)
        rounds += 1
    t.join()
    print(got == [(i, i * i) for i in range(50)], rounds > 0, done.recv(), done.try_recv(), len(done))
main()
