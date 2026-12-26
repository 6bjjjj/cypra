# module base64
#
# Encodes 128 KB and decodes the text again, 8192 times each, every time into a new buffer.
import base64, time
from notify import notify, notify_with_pid

STR_SIZE = 131072
TRIES = 8192

def main():
    for src, dst in [(b"hello", b"aGVsbG8="), (b"world", b"d29ybGQ=")]:
        assert base64.b64encode(src) == dst
        assert base64.b64decode(dst) == src

    data = b"a" * STR_SIZE
    text = base64.b64encode(data)
    back = base64.b64decode(text)

    notify_with_pid("Cypra")
    start = time.time()
    encoded = 0
    for _ in range(TRIES): encoded += len(base64.b64encode(data))
    encoding = time.time() - start
    start = time.time()
    decoded = 0
    for _ in range(TRIES): decoded += len(base64.b64decode(text))
    decoding = time.time() - start
    notify("stop")

    print(f"encode {data[:4].decode()}... to {text[:4].decode()}...: {encoded}, {encoding:.2f}")
    print(f"decode {text[:4].decode()}... to {back[:4].decode()}...: {decoded}, {decoding:.2f}")
