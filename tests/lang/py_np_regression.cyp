import numpy as np

np.random.seed(0)
X = 2 * np.random.rand(100, 1)
y = 4 + 3 * X + np.random.randn(100, 1)
# normal equation
X_b = np.c_[np.ones((100, 1)), X]
theta_best = np.linalg.inv(X_b.T.dot(X_b)).dot(X_b.T).dot(y)
print("theta:", theta_best.ravel())
# batch gradient descent
eta = 0.1
n_iterations = 1000
m = 100
theta = np.random.randn(2, 1)
for iteration in range(n_iterations):
    gradients = 2 / m * X_b.T.dot(X_b.dot(theta) - y)
    theta = theta - eta * gradients
print("GD:", theta.ravel())
# stochastic gradient descent
def learning_schedule(t, t0=5, t1=50):
    return t0 / (t + t1)
theta = np.random.randn(2, 1)
for epoch in range(50):
    for i in range(m):
        random_index = np.random.randint(m)
        xi = X_b[random_index:random_index + 1]
        yi = y[random_index:random_index + 1]
        gradients = 2 * xi.T.dot(xi.dot(theta) - yi)
        eta = learning_schedule(epoch * m + i)
        theta = theta - eta * gradients
print("SGD:", np.round(theta.ravel(), 6))
y_pred = X_b.dot(theta_best)
mse = np.mean((y - y_pred) ** 2)
r2 = 1 - np.sum((y - y_pred) ** 2) / np.sum((y - y.mean()) ** 2)
print(f"MSE={mse:.4f} R2={r2:.4f}")
svd_theta, residuals, rank, s = np.linalg.lstsq(X_b, y, rcond=1e-6)
print(np.allclose(svd_theta, theta_best), rank)
