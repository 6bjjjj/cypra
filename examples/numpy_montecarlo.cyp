# Monte Carlo: pi, the price of an option, and a random walk. Runs unchanged with Python and numpy; --time shows the seconds.
import numpy as np
import sys
import time

def estimate_pi(rng, n):
    x, y = rng.random(n), rng.random(n)
    return 4.0 * (x * x + y * y <= 1.0).mean()

def normal_cdf(x):
    # Abramowitz and Stegun 26.2.17
    t = 1.0 / (1.0 + 0.2316419 * abs(x))
    p = np.polyval([1.330274429, -1.821255978, 1.781477937, -0.356563782, 0.319381530, 0.0], t)
    q = p * np.exp(-x * x / 2.0) / np.sqrt(2.0 * np.pi)
    return 1.0 - q if x > 0 else q

def option_price(rng, spot, strike, rate, vol, years, paths):
    # European call: the mean discounted payoff, with antithetic numbers to reduce the error
    z = rng.standard_normal(paths // 2)
    z = np.concatenate((z, -z))
    end = spot * np.exp((rate - vol ** 2 / 2.0) * years + vol * np.sqrt(years) * z)
    payoff = np.exp(-rate * years) * np.maximum(end - strike, 0.0)
    return payoff.mean(), payoff.std() / np.sqrt(paths)

def black_scholes(spot, strike, rate, vol, years):
    d1 = (np.log(spot / strike) + (rate + vol ** 2 / 2.0) * years) / (vol * np.sqrt(years))
    d2 = d1 - vol * np.sqrt(years)
    return spot * normal_cdf(d1) - strike * np.exp(-rate * years) * normal_cdf(d2)

def walks(rng, count, steps):
    moves = rng.choice(np.array([-1, 1]), (count, steps))
    path = moves.cumsum(axis=1)
    return path[:, -1], np.abs(path).max(axis=1), (path == 0).any(axis=1)

def main():
    rng = np.random.default_rng(2024)
    start = time.perf_counter()
    for n in [1000, 100000, 4000000]:
        e = estimate_pi(rng, n)
        print(f"pi with {n:>7} points: {e:.6f}  error {abs(e - np.pi):.6f}")
    price, error = option_price(rng, 100.0, 105.0, 0.03, 0.2, 1.0, 2000000)
    exact = black_scholes(100.0, 105.0, 0.03, 0.2, 1.0)
    print(f"option: {price:.4f} +- {error:.4f}, exact {exact:.4f}, within 4 errors: {abs(price - exact) < 4 * error}")
    end, far, back = walks(rng, 5000, 400)
    elapsed = time.perf_counter() - start
    print(f"walk of 400 steps: mean {end.mean():.3f}, spread {end.std():.3f} (theory 20), farthest {far.mean():.2f}, came back {back.mean():.3f}")
    counts, edges = np.histogram(end, bins=9, range=(-54, 54))
    for i in range(len(counts)):
        print(f"{edges[i]:>6.0f} {'*' * int(counts[i] // 25)}")
    if "--time" in sys.argv: print(f"{elapsed:.3f} s")
main()
