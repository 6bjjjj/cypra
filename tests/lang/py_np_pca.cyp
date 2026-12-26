import numpy as np

def pca(X, k):
    X_meaned = X - np.mean(X, axis=0)
    cov_mat = np.cov(X_meaned, rowvar=False)
    eigen_values, eigen_vectors = np.linalg.eigh(cov_mat)
    sorted_index = np.argsort(eigen_values)[::-1]
    sorted_eigenvalue = eigen_values[sorted_index]
    sorted_eigenvectors = eigen_vectors[:, sorted_index]
    subset = sorted_eigenvectors[:, 0:k]
    return np.dot(subset.transpose(), X_meaned.transpose()).transpose(), sorted_eigenvalue

np.random.seed(10)
X = np.random.randint(10, 50, 100).reshape(20, 5)
Z, ev = pca(X, 2)
print(np.abs(Z[:3]).round(4), (ev / ev.sum()).round(4))
U, S, Vt = np.linalg.svd(X - X.mean(axis=0), full_matrices=False)
print(np.allclose(S ** 2 / (len(X) - 1), ev), np.allclose(np.abs(Z), np.abs((U * S)[:, :2])))
# k nearest neighbours
def knn_predict(X_train, y_train, x, k=3):
    d = np.sqrt(np.sum((X_train - x) ** 2, axis=1))
    k_idx = np.argsort(d)[:k]
    labels, counts = np.unique(y_train[k_idx], return_counts=True)
    return labels[np.argmax(counts)]
Xt = np.array([[1, 1], [1, 2], [5, 5], [6, 5], [5, 6]])
yt = np.array([0, 0, 1, 1, 1])
print([int(knn_predict(Xt, yt, np.array(p))) for p in [[0, 0], [6, 6]]])
# distances, one-hot, standardising, covariance
A = np.arange(6).reshape(3, 2)
D = np.sqrt(((A[:, None] - A[None]) ** 2).sum(-1))
print(D.round(3))
labels = np.array([0, 2, 1])
print(np.eye(3)[labels], np.eye(3, dtype=int)[labels].argmax(axis=1))
M = np.array([[4.0, 2.0], [1.0, 3.0]])
w, v = np.linalg.eig(M)
print(np.sort(w.real), np.linalg.det(M).round(6), np.linalg.matrix_rank(M), np.trace(M))
P = np.array([[0.9, 0.1], [0.5, 0.5]])
state = np.array([1.0, 0.0])
for _ in range(50): state = state @ P
print(state.round(6), np.linalg.matrix_power(P, 3).round(4))
print(np.linalg.norm(M), np.linalg.norm(M, 'fro'), np.linalg.norm([3, 4], 1), np.linalg.cond(M).round(4))
