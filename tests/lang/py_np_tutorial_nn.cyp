import numpy as np

def sigmoid(x):
    return 1 / (1 + np.exp(-x))
def sigmoid_derivative(x):
    return x * (1 - x)

X = np.array([[0, 0], [0, 1], [1, 0], [1, 1]])
y = np.array([[0], [1], [1], [0]])
np.random.seed(42)
input_size, hidden_size, output_size = 2, 4, 1
W1 = np.random.uniform(-1, 1, (input_size, hidden_size))
b1 = np.zeros((1, hidden_size))
W2 = np.random.uniform(-1, 1, (hidden_size, output_size))
b2 = np.zeros((1, output_size))
lr = 0.5
for epoch in range(5000):
    hidden = sigmoid(X @ W1 + b1)
    output = sigmoid(hidden @ W2 + b2)
    error = y - output
    if epoch % 1000 == 0:
        print(f"epoch {epoch}, loss {np.mean(np.square(error)):.6f}")
    d_output = error * sigmoid_derivative(output)
    d_hidden = d_output.dot(W2.T) * sigmoid_derivative(hidden)
    W2 += hidden.T.dot(d_output) * lr
    b2 += np.sum(d_output, axis=0, keepdims=True) * lr
    W1 += X.T.dot(d_hidden) * lr
    b1 += np.sum(d_hidden, axis=0, keepdims=True) * lr
print(np.round(output, 3))
print((output > 0.5).astype(int).ravel())

# softmax classifier on a spiral
N, D, K = 50, 2, 3
np.random.seed(0)
Xs = np.zeros((N * K, D))
ys = np.zeros(N * K, dtype='uint8')
for j in range(K):
    ix = range(N * j, N * (j + 1))
    r = np.linspace(0.0, 1, N)
    t = np.linspace(j * 4, (j + 1) * 4, N) + np.random.randn(N) * 0.2
    Xs[ix] = np.c_[r * np.sin(t), r * np.cos(t)]
    ys[ix] = j
h = 20
W = 0.01 * np.random.randn(D, h)
b = np.zeros((1, h))
Wo = 0.01 * np.random.randn(h, K)
bo = np.zeros((1, K))
num_examples = Xs.shape[0]
for i in range(301):
    hidden_layer = np.maximum(0, np.dot(Xs, W) + b)
    scores = np.dot(hidden_layer, Wo) + bo
    exp_scores = np.exp(scores)
    probs = exp_scores / np.sum(exp_scores, axis=1, keepdims=True)
    correct_logprobs = -np.log(probs[range(num_examples), ys])
    data_loss = np.sum(correct_logprobs) / num_examples
    reg_loss = 0.5 * 1e-3 * np.sum(W * W) + 0.5 * 1e-3 * np.sum(Wo * Wo)
    loss = data_loss + reg_loss
    if i % 100 == 0:
        print("iteration %d: loss %f" % (i, loss))
    dscores = probs
    dscores[range(num_examples), ys] -= 1
    dscores /= num_examples
    dWo = np.dot(hidden_layer.T, dscores)
    dbo = np.sum(dscores, axis=0, keepdims=True)
    dhidden = np.dot(dscores, Wo.T)
    dhidden[hidden_layer <= 0] = 0
    dW = np.dot(Xs.T, dhidden)
    db = np.sum(dhidden, axis=0, keepdims=True)
    dWo += 1e-3 * Wo
    dW += 1e-3 * W
    W += -1.0 * dW
    b += -1.0 * db
    Wo += -1.0 * dWo
    bo += -1.0 * dbo
predicted_class = np.argmax(np.dot(np.maximum(0, np.dot(Xs, W) + b), Wo) + bo, axis=1)
print('training accuracy: %.2f' % (np.mean(predicted_class == ys)))
