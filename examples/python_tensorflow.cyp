import python.os as pyos
pyos.environ["TF_CPP_MIN_LOG_LEVEL"] = "3"
pyos.environ["TF_ENABLE_ONEDNN_OPTS"] = "0"
from python import tensorflow as tf, numpy as np
from python import keras
import time, math

keras.utils.set_random_seed(1)
# two spirals: computed in Cypra, learned by a neural network
def spiral(n: int) -> (list[list[float]], list[int]):
    xs, ys = [], []
    for i in range(n):
        a = i / n * 3 * math.pi + 0.5
        side = i % 2
        r = a / 10 * (1 if side == 0 else -1)
        xs.append([r * math.cos(a), r * math.sin(a)])
        ys.append(side)
    return xs, ys
xs, ys = spiral(1000)
x = np.array(xs, dtype="float32")
y = np.array(ys)
model = keras.Sequential([
    keras.layers.Input(shape=(2,)),
    keras.layers.Dense(64, activation="relu"),
    keras.layers.Dense(64, activation="relu"),
    keras.layers.Dense(1, activation="sigmoid"),
])
model.compile(optimizer=keras.optimizers.Adam(0.01), loss="binary_crossentropy", metrics=["accuracy"])
class Watch:
    best: float = 0.0
    epochs: int = 0
w = Watch()
def on_end(epoch: int, logs: Py):
    w.epochs += 1
    w.best = max(w.best, float(logs["accuracy"]))
t = time.perf_counter()
model.fit(x, y, epochs=60, batch_size=64, verbose=0, callbacks=[keras.callbacks.LambdaCallback(on_epoch_end=on_end)])
print(f"tensorflow {tf.__version__}: {w.epochs} epochs in {time.perf_counter() - t:.1f} s, best accuracy {w.best:.3f}")
p: list[list[float]] = model.predict(x[:4], verbose=0).tolist()
print([round(q[0]) for q in p], ys[:4])
v = tf.Variable(3.0)
with tf.GradientTape() as tape:
    loss = v * v + 2.0 * v
print("gradient", float(tape.gradient(loss, v)))
