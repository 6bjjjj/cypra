# wave: WAV files, with the names of Python's module.
#
#   import wave
#   with wave.open("tone.wav", "wb") as w:
#       w.setnchannels(1); w.setsampwidth(2); w.setframerate(44100)
#       w.writeframes(data)                                 # bytes: for 16 bits two per sample, the lower one first (bits.append_i16)
#   with wave.open("tone.wav") as r: print(r.getparams());  data = r.readframes(r.getnframes())
#
# Differences from Python: one class reads and writes, so Wave_read and Wave_write are the same; the file is kept in memory while it is open and written
# by close() or at the end of 'with'; getmarkers() does not exist.
from _wave import Error, Wave as Wave_read, Wave as Wave_write, open_wave as open
WAVE_FORMAT_PCM = 1
