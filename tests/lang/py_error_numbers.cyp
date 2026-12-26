# errno of an error that no table lists is CPython's: a datagram that is too large is refused by the system before anything is sent (10040 on Windows, EMSGSIZE elsewhere)
import socket
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try: s.sendto(b"x" * 70000, ("127.0.0.1", 9))
except OSError as e: print(type(e).__name__, e.errno)
s.close()
