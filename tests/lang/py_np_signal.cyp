import numpy as np

fs = 500
t = np.arange(0, 1, 1 / fs)
signal = np.sin(2 * np.pi * 5 * t) + 0.5 * np.sin(2 * np.pi * 50 * t)
np.random.seed(0)
noisy = signal + 0.3 * np.random.normal(size=t.shape)
fft_vals = np.fft.fft(noisy)
freqs = np.fft.fftfreq(len(t), 1 / fs)
mag = np.abs(fft_vals)[:len(t) // 2]
top = np.argsort(mag)[-2:][::-1]
print("dominant:", freqs[top], np.round(mag[top], 3))
fft_vals[np.abs(freqs) > 20] = 0
filtered = np.real(np.fft.ifft(fft_vals))
print("filtered:", np.round(filtered[:5], 4), np.round(np.sqrt(np.mean((filtered - np.sin(2 * np.pi * 5 * t)) ** 2)), 6))
def moving_average(x, w):
    return np.convolve(x, np.ones(w), 'valid') / w
print(moving_average(np.array([1, 2, 3, 4, 5, 6]), 3))
window = np.hanning(51)
print(window.sum(), np.hamming(5), np.blackman(5).round(4))
smooth = np.convolve(window / window.sum(), noisy, mode='same')
print(smooth[100:103].round(5), len(smooth))
power = np.abs(np.fft.rfft(signal * np.hanning(len(signal)))) ** 2
print(np.fft.rfftfreq(len(signal), 1 / fs)[power.argmax()])
corr = np.correlate(signal, signal, mode='full')
print(corr.argmax(), corr.max().round(6), np.diff(np.sign(signal)).nonzero()[0][:5])
db = 20 * np.log10(np.maximum(mag, 1e-10))
print(db[:3].round(3))
