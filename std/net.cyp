# TCP connections: a client and a server.
#
#     with net.connect("localhost", 7000, timeout=5) as c:
#         c.send_text("hello\n")
#         print(c.readline())
#
#     def echo(c: net.Connection):                  # runs on a thread of its own for every client
#         for line in c: c.send_text(line)
#     with net.listen(7000) as server: server.serve(echo)
#
# This replaces Python's socket and socketserver. Connections read through a buffer, so recv, readline and read_exactly can be
# mixed. All failures are OSError (TimeoutError, ConnectionClosed, TLSError).
# connect_tls() opens an encrypted connection. There are no encrypted servers and there is no UDP.
# A connection may be passed to a spawned function; from then on only one side should use and close it.

extern def cys_tcp_connect(host: str, port: int, timeout: float) -> int
extern def cys_tcp_listen(host: str, port: int, backlog: int) -> int
extern def cys_tcp_accept(listener: int) -> int
extern def cys_tcp_send(h: int, data: list[u8])
extern def cys_tcp_recv(h: int, max: int) -> list[u8]
extern def cys_tcp_close(h: int)
extern def cys_own(h: int) -> File
extern def cys_tcp_port(h: int) -> int
extern def cys_tcp_poll(h: int, seconds: float) -> bool
extern def cys_tcp_timeout(h: int, seconds: float)
extern def cys_tcp_shutdown(h: int)
extern def cys_tls_connect(sock: int, host: str, verify: bool) -> int
extern def cys_tls_send(h: int, data: list[u8])
extern def cys_tls_recv(h: int, max: int) -> list[u8]
extern def cys_tls_close(h: int)

type TimeoutError = _TimeoutError           # the built-in one
# The peer closed the connection in the middle of something.
class ConnectionClosed(ConnectionError): pass
# The handshake failed or the certificate of the server is not valid.
class TLSError(OSError): pass

def _convert(e: OSError) -> OSError:
    if "timed out" in e.message: return TimeoutError("timed out")
    return TLSError(e.message[5:]) if e.message.startswith("TLS: ") else e

class Connection:
    _h: int
    _buf: list[u8] = []
    _pos: int = 0                   # what is before it in _buf has been read
    closed: bool = False
    _tls: int = -1                  # handle of the TLS layer, or -1
    _own: File? = None              # closes the socket when the last object with it is gone

    def send(self, data: list[u8]):
        try:
            if self._tls >= 0: cys_tls_send(self._tls, data)
            else: cys_tcp_send(self._h, data)
        except OSError as e: raise _convert(e)
    def send_text(self, text: str): self.send(text.encode())

    # Waits for more data and appends it to the buffer; False at the end of the stream.
    def _fill(self) -> bool:
        if self._pos == len(self._buf):
            self._buf.clear()
            self._pos = 0
        try: data = cys_tls_recv(self._tls, 65536) if self._tls >= 0 else cys_tcp_recv(self._h, 65536)
        except OSError as e: raise _convert(e)
        self._buf.extend(data)
        return len(data) > 0
    def _take(self, n: int) -> list[u8]:
        r = self._buf[self._pos:self._pos + n]
        self._pos += len(r)
        return r

    # 1 to n bytes, as soon as there are any; empty when the peer has closed.
    def recv(self, n: int = 65536) -> list[u8]:
        if self._pos == len(self._buf): self._fill()
        return self._take(n)
    # Exactly n bytes; raises ConnectionClosed when the stream ends before.
    def read_exactly(self, n: int) -> list[u8]:
        while len(self._buf) - self._pos < n:
            if not self._fill(): raise ConnectionClosed(f"connection closed after {len(self._buf) - self._pos} of {n} bytes")
        return self._take(n)
    # Everything up to the end of the stream.
    def read_all(self) -> list[u8]:
        while self._fill(): pass
        return self._take(len(self._buf))
    # Up to and including `end`, or what is left at the end of the stream. Raises ValueError beyond `limit` bytes.
    def read_until(self, end: list[u8] = b"\n", limit: int = 1 << 20) -> list[u8]:
        n = len(end)
        last = end[-1]
        done = 0                    # bytes after _pos that have been searched
        while True:
            buf = self._buf
            for i in range(self._pos + done, len(buf)):
                if buf[i] == last and (n == 1 or (i + 1 - n >= self._pos and buf[i + 1 - n:i + 1] == end)): return self._take(i + 1 - self._pos)
            done = len(buf) - self._pos
            if done > limit: raise ValueError(f"line longer than {limit} bytes")
            if not self._fill(): return self._take(done)
    # The next line with its "\n"; "" at the end of the stream.
    def readline(self, limit: int = 1 << 20) -> str: return self.read_until(b"\n", limit).decode()
    def __iter__(self) -> Iterator[str]:
        while True:
            s = self.readline()
            if not s: return
            yield s

    # Is there something to read, the end of the stream included? Waits up to `timeout` seconds for it; below 0 as long as it takes.
    def poll(self, timeout: float = 0) -> bool:
        if self._tls >= 0: raise ValueError("poll() does not work on encrypted connections")
        return self._pos < len(self._buf) or cys_tcp_poll(self._h, timeout)
    # Has the peer closed the connection, or its sending side? Does not wait.
    def at_eof(self) -> bool:
        try:
            while len(self._buf) - self._pos < 65536 and cys_tcp_poll(self._h, 0):
                if not self._fill(): return True
        except OSError: return True             # reset by the peer
        return False
    # The limit in seconds for every later send and receive; 0 waits forever.
    def settimeout(self, seconds: float): cys_tcp_timeout(self._h, seconds)
    # Tells the peer that nothing more will be sent: it reads the end of the stream. Receiving goes on.
    def shutdown(self): cys_tcp_shutdown(self._h)
    def close(self):
        self.closed = True
        if self._tls >= 0: cys_tls_close(self._tls)
        cys_tcp_close(self._h)
    # Encrypts the connection from here on, as the client. `host` is the name that the certificate must have been made out to.
    def start_tls(self, host: str, verify: bool = True):
        if self._tls >= 0: raise ValueError("this connection is encrypted already")
        if self._pos < len(self._buf): raise ValueError("there is unread data on this connection")
        try: self._tls = cys_tls_connect(self._h, host, verify)
        except OSError as e: raise _convert(e)
    @property
    def encrypted(self) -> bool: return self._tls >= 0
    @property
    def local_port(self) -> int: return cys_tcp_port(self._h)
    def __enter__(self) -> Connection: return self
    def __exit__(self): self.close()
    def __repr__(self) -> str: return f"<Connection {self._h}{' closed' if self.closed else ''}>"

def _connection(h: int) -> Connection:
    c = Connection(h)
    c._own = cys_own(h)
    return c

# Connects to a server. The timeout in seconds holds for connecting and for every later send and receive; 0 waits forever.
def connect(host: str, port: int, timeout: float = 0) -> Connection:
    try: return _connection(cys_tcp_connect(host, port, timeout))
    except OSError as e: raise _convert(e)

# Connects and encrypts with TLS 1.2 or 1.3. The operating system checks the certificate (SChannel on Windows, OpenSSL elsewhere) and
# TLSError says what is wrong with it. verify=False accepts every certificate: then somebody in between can read everything.
def connect_tls(host: str, port: int = 443, timeout: float = 0, verify: bool = True) -> Connection:
    c = connect(host, port, timeout)
    try: c.start_tls(host, verify)
    except OSError as e:
        c.close()
        raise e
    return c

class Listener:
    _h: int
    host: str
    port: int                       # the real one, also when 0 was asked for
    closed: bool = False
    _own: File? = None
    # Waits for the next client.
    def accept(self) -> Connection: return _connection(cys_tcp_accept(self._h))
    # Calls handler(connection) for every client on a new thread, until close() is called (from any thread). The connection
    # is closed when the handler returns; what the handler raises is printed.
    def serve(self, handler: fn(Connection) -> None):
        while True:
            try: c = self.accept()
            except OSError as e:
                if self.is_open(): continue
                return
            spawn _handle(c, handler)
    def is_open(self) -> bool:
        try: return cys_tcp_port(self._h) > 0
        except OSError: return False
    def close(self):
        self.closed = True
        cys_tcp_close(self._h)
    def __iter__(self) -> Iterator[Connection]:
        while self.is_open(): yield self.accept()
    def __enter__(self) -> Listener: return self
    def __exit__(self): self.close()

def _handle(c: Connection, handler: fn(Connection) -> None):
    try: handler(c)
    except Exception as e: eprint(f"error in connection handler: {type(e)}: {e}")
    finally: c.close()

# Port 0 picks a free one (see `port`). The host "" accepts connections from other computers. `backlog` is how many clients
# may wait for accept(); the system lowers it to its own limit (200 on Windows) and refuses the clients beyond.
def listen(port: int = 0, host: str = "127.0.0.1", backlog: int = 1024) -> Listener:
    h = cys_tcp_listen(host, port, backlog)
    l = Listener(h, host, cys_tcp_port(h))
    l._own = cys_own(h)
    return l
