import numpy as np
for name in ["new", "old"]:
    if name == "new":
        r = np.random.default_rng(7)
        print(r.standard_gamma(0.5, 3), r.gamma(2.5, 2.0, 3), r.beta(0.5, 0.5, 2), r.beta(2, 3, 2), r.chisquare(4, 2), r.f(3, 5, 2), r.standard_t(4, 2), r.standard_cauchy(2))
        print(r.pareto(3, 2), r.weibull(2, 2), r.power(3, 2), r.laplace(1, 2, 3), r.gumbel(0, 1, 2), r.logistic(size=2), r.rayleigh(2, 2), r.lognormal(0, 1, 2))
        print(r.triangular(0, 1, 4, 3), r.geometric(0.5, 5), r.geometric(0.05, 5), r.negative_binomial(3, 0.4, 5), r.multinomial(20, [0.2, 0.3, 0.5]), r.multinomial(10, [0.5, 0.5], size=2), r.dirichlet([1, 2, 3]), r.dirichlet([0.05, 0.02], size=2))
        print(r.normal([0, 10, 100], 1), r.normal(0, [1, 100], size=(2, 2)), r.uniform([0, 5], [1, 6]), r.poisson([1, 50], size=(2, 2)), r.binomial([5, 100], 0.5), r.exponential([1, 10]), r.bytes(5).hex())
        print(r.multivariate_normal([0, 0], [[1, 0], [0, 1]], size=1000).shape)
    else:
        np.random.seed(7)
        print(np.random.standard_gamma(0.5, 3), np.random.gamma(2.5, 2.0, 3), np.random.beta(0.5, 0.5, 2), np.random.beta(2, 3, 2), np.random.chisquare(4, 2), np.random.f(3, 5, 2), np.random.standard_t(4, 2), np.random.standard_cauchy(2))
        print(np.random.pareto(3, 2), np.random.weibull(2, 2), np.random.power(3, 2), np.random.laplace(1, 2, 3), np.random.gumbel(0, 1, 2), np.random.logistic(size=2), np.random.rayleigh(2, 2), np.random.lognormal(0, 1, 2))
        print(np.random.triangular(0, 1, 4, 3), np.random.geometric(0.5, 5), np.random.geometric(0.05, 5), np.random.negative_binomial(3, 0.4, 5), np.random.multinomial(20, [0.2, 0.3, 0.5]), np.random.dirichlet([1, 2, 3], size=2), np.random.exponential(2, 2))
        print(np.random.normal([0, 10], 1), np.random.uniform(0, [1, 2]), np.random.sample(2), np.random.randint(0, 5, 4), np.random.bytes(3).hex())
