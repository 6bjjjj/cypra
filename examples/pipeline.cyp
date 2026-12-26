# Threads without data races: every thread has its own memory, values travel through channels.
def is_prime(n: int) -> bool:
    if n < 2: return False
    d = 2
    while d * d <= n:
        if n % d == 0: return False
        d += 1
    return True


def worker(jobs: Channel[int], results: Channel[(int, bool)]):
    for n in jobs:
        results.send((n, is_prime(n)))


def main():
    jobs = Channel[int](100)
    results = Channel[(int, bool)](100)
    workers = [spawn worker(jobs, results) for _ in range(4)]
    numbers = [1_000_000_007, 1_000_000_008, 998_244_353, 12_345_678_917, 97, 91]
    for n in numbers: jobs.send(n)
    jobs.close()
    answers: dict[int, bool] = {}
    for _ in numbers:
        r = results.recv()
        if r is not None: answers[r[0]] = r[1]
    for w in workers: w.join()
    for n in numbers: print(f"{n:>14,} {'prime' if answers[n] else 'composite'}")
