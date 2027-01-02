# Network connections as in Python's socket: TCP and UDP over IPv4 and IPv6.
#
#     import socket
#     with socket.create_connection(("example.com", 80), timeout=5) as s:
#         s.sendall(b"GET / HTTP/1.0\r\n\r\n")
#         print(s.recv(1024))
#     server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
#     server.bind(("127.0.0.1", 9000));  server.listen()
#     conn, addr = server.accept()
#
# The module net is simpler for new programs. With threads (module threading) or asyncio, waiting for the network lets the others run.
# Differences from Python: a TCP server gets its address at listen(), not at bind(); SO_REUSEADDR is always as it should be, and most
# other options are accepted without effect. There are no Unix sockets and no raw sockets. Encryption: net.connect_tls().

extern def cys_tcp_connect(host: str, port: int, timeout: float) -> int threadsafe
extern def cys_tcp_listen(host: str, port: int, backlog: int) -> int threadsafe
extern def cys_tcp_accept(listener: int) -> int threadsafe
extern def cys_tcp_send(h: int, data: list[u8]) threadsafe
extern def cys_tcp_recv(h: int, max: int) -> list[u8] threadsafe
extern def cys_tcp_close(h: int) threadsafe
extern def cys_own(h: int) -> File threadsafe
extern def cys_tcp_poll(h: int, seconds: float) -> bool threadsafe
extern def cys_tcp_timeout(h: int, seconds: float) threadsafe
extern def cys_tcp_shutdown(h: int) threadsafe
extern def cys_sock_address(h: int, peer: bool) -> str threadsafe
extern def cys_resolve(host: str, v6: bool) -> str threadsafe
extern def cys_udp_open(v6: bool) -> int threadsafe
extern def cys_udp_bind(h: int, host: str, port: int) threadsafe
extern def cys_udp_send(h: int, data: list[u8], host: str, port: int) threadsafe
extern def cys_udp_recv(h: int, max: int) -> list[u8] threadsafe
extern def cys_udp_sender() -> str threadsafe
extern def cys_sock_option(h: int, option: int, value: int) threadsafe
extern def cys_hostname() -> str threadsafe

AF_UNSPEC = 0
AF_INET = 2
AF_INET6 = 23
SOCK_STREAM = 1
SOCK_DGRAM = 2
SOL_SOCKET = 65535
SO_REUSEADDR = 4
SO_REUSEPORT = 15
SO_KEEPALIVE = 8
SO_BROADCAST = 32
SO_RCVBUF = 4098
SO_SNDBUF = 4097
SO_ERROR = 4103
IPPROTO_IP = 0
IPPROTO_TCP = 6
IPPROTO_UDP = 17
IPPROTO_IPV6 = 41
TCP_NODELAY = 1
SHUT_RD = 0
SHUT_WR = 1
SHUT_RDWR = 2
SOMAXCONN = 2147483647
INADDR_ANY = 0
has_ipv6 = True
type error = OSError
type timeout = _TimeoutError
class gaierror(OSError): pass
class herror(OSError): pass
_default: list[float?] = [None]

def _address(text: str) -> (str, int):
    host, _, port = text.partition("\t")
    return (host.removeprefix("::ffff:"), int(port) if port else 0)

class socket:
    family: int = 2
    type: int = 1
    proto: int = 0
    _h: int = -1
    _limit: float? = None
    _bound: (str, int) = ("", 0)
    _is_open: bool = True
    _own: File? = None              # closes the socket when the last object with it is gone
    def __init__(self, family: int = 2, type: int = 1, proto: int = 0):
        self.family = family
        self.type = type
        self.proto = proto
        self._limit = _default[0]
        if type == SOCK_DGRAM: self._opened(cys_udp_open(family == AF_INET6))
    def _opened(self, h: int):
        self._h = h
        self._own = cys_own(h)
        t = self._limit
        if t is not None: cys_tcp_timeout(h, max(t, 0.001))
    def _use(self) -> int:
        if not self._is_open: raise OSError("[Errno 9] Bad file descriptor")
        if self._h < 0: raise OSError("[Errno 107] Transport endpoint is not connected")
        return self._h
    def connect(self, address: (str, int)):
        if self.type == SOCK_DGRAM:
            self._bound = address
            return
        self._opened(cys_tcp_connect(address[0], address[1], self._limit ?? 0.0))
    # 0, or the number of the error
    def connect_ex(self, address: (str, int)) -> int:
        try: self.connect(address)
        except OSError as e: return e.errno ?? 1
        return 0
    def bind(self, address: (str, int)):
        if self.type == SOCK_DGRAM: cys_udp_bind(self._use(), address[0], address[1])
        else: self._bound = address
    def listen(self, backlog: int = 128):
        self._h = cys_tcp_listen(self._bound[0], self._bound[1], backlog)
        self._own = cys_own(self._h)
    # (connection, (host, port))
    def accept(self) -> (socket, (str, int)):
        h = self._use()
        t = self._limit
        if t is not None and not cys_tcp_poll(h, t): raise TimeoutError("timed out")
        c = socket(self.family)
        c._opened(cys_tcp_accept(h))
        return (c, _address(cys_sock_address(c._h, True)))
    # 1 to bufsize bytes; empty when the other side has closed the connection
    def recv(self, bufsize: int, flags: int = 0) -> list[u8]:
        h = self._use()
        t = self._limit
        if t is not None and t <= 0.0 and not cys_tcp_poll(h, 0.0): raise BlockingIOError("[Errno 11] Resource temporarily unavailable")
        try: return cys_udp_recv(h, bufsize) if self.type == SOCK_DGRAM else cys_tcp_recv(h, bufsize)
        except TimeoutError: raise TimeoutError("timed out")
    def recv_into(self, buffer: list[u8], nbytes: int = 0) -> int:
        d = self.recv(nbytes if nbytes > 0 else len(buffer))
        for i in range(len(d)): buffer[i] = d[i]
        return len(d)
    def recvfrom(self, bufsize: int, flags: int = 0) -> (list[u8], (str, int)):
        d = self.recv(bufsize)
        return (d, _address(cys_udp_sender()) if self.type == SOCK_DGRAM else self.getpeername())
    def sendall(self, data: list[u8], flags: int = 0): self.send(data)
    def send(self, data: list[u8], flags: int = 0) -> int:
        if self.type == SOCK_DGRAM: cys_udp_send(self._use(), data, self._bound[0], self._bound[1])
        else: cys_tcp_send(self._use(), data)
        return len(data)
    # sendto(data, address) or sendto(data, flags, address)
    def sendto(self, data: list[u8], address, more=None) -> int:
        if more is None: cys_udp_send(self._use(), data, address[0], address[1])
        else: cys_udp_send(self._use(), data, more[0], more[1])
        return len(data)
    def close(self):
        if self._is_open and self._h >= 0: cys_tcp_close(self._h)
        self._is_open = False
    def shutdown(self, how: int):
        if how != SHUT_RD: cys_tcp_shutdown(self._use())
    def detach(self) -> int:
        self._is_open = False
        return self._h
    def settimeout(self, value: float?):
        self._limit = value
        if self._h >= 0: cys_tcp_timeout(self._h, 0.0 if value is None else max(value, 0.001))
    def gettimeout(self) -> float?: return self._limit
    def setblocking(self, flag: bool): self.settimeout(None if flag else 0.0)
    def getblocking(self) -> bool: return self._limit is None
    def fileno(self) -> int: return self._h if self._is_open else -1
    def getsockname(self) -> (str, int): return _address(cys_sock_address(self._h, False)) if self._h >= 0 else self._bound
    def getpeername(self) -> (str, int): return _address(cys_sock_address(self._use(), True))
    def setsockopt(self, level: int, optname: int, value: int):
        if self._h < 0: return
        if level == SOL_SOCKET and optname == SO_BROADCAST: cys_sock_option(self._h, 1, value)
        elif level == IPPROTO_TCP and optname == TCP_NODELAY: cys_sock_option(self._h, 2, value)
        elif level == SOL_SOCKET and optname == SO_KEEPALIVE: cys_sock_option(self._h, 3, value)
    def getsockopt(self, level: int, optname: int) -> int: return 0
    # A file that reads from and writes to the connection; the mode has to be written in the call: "r" and "w" for text, "rb", "wb", "rwb"
    def makefile(self, mode: Literal = "r", buffering: int? = None, encoding: str? = None, newline: str? = None):
        if "b" in mode: return SocketFile[list[u8]](self)
        else: return SocketFile[str](self)
    def __enter__(self) -> socket: return self
    def __exit__(self): self.close()
    def __repr__(self) -> str: return f"<socket.socket fd={self.fileno()}, family={self.family}, type={self.type}, proto={self.proto}{', laddr=' + str(self.getsockname()) if self._is_open and self._h >= 0 else ''}>"
type SocketType = socket

class SocketFile[T]:
    _s: socket
    _buf: list[u8] = []
    _kind: list[T] = []                 # decides whether contents are texts or bytes
    closed: bool = False
    def _out(self, b: list[u8]) -> T:
        if isinstance(self._kind, list[str]): return b.decode().replace("\r\n", "\n")
        else: return b
    def _more(self) -> bool:
        d = self._s.recv(65536)
        self._buf.extend(d)
        return len(d) > 0
    def _take(self, n: int) -> T:
        r = self._buf[:n]
        self._buf = self._buf[n:]
        return self._out(r)
    def read(self, size: int = -1) -> T:
        while size < 0 or len(self._buf) < size:
            if not self._more(): break
        return self._take(len(self._buf) if size < 0 else size)
    def readline(self, limit: int = -1) -> T:
        i = self._buf.find(b"\n")
        while i < 0 and self._more(): i = self._buf.find(b"\n")
        return self._take(len(self._buf) if i < 0 else i + 1)
    def readlines(self) -> list[T]: return [x for x in self]
    def write(self, data: T) -> int:
        if isinstance(data, str): self._s.sendall(data.encode())
        else: self._s.sendall(data)
        return len(data)
    def flush(self): pass
    def close(self): self.closed = True
    def __iter__(self) -> Iterator[T]:
        while True:
            x = self.readline()
            if len(x) == 0: return
            yield x
    def __enter__(self) -> SocketFile[T]: return self
    def __exit__(self): self.close()

def create_connection(address: (str, int), timeout: float? = None, source_address: (str, int)? = None) -> socket:
    s = socket()
    s.settimeout(timeout)
    s.connect(address)
    return s
def create_server(address: (str, int), family: int = 2, backlog: int = 128, reuse_port: bool = False, dualstack_ipv6: bool = False) -> socket:
    s = socket(family)
    s.bind(address)
    s.listen(backlog)
    return s
def setdefaulttimeout(timeout: float?): _default[0] = timeout
def getdefaulttimeout() -> float?: return _default[0]
def gethostname() -> str: return cys_hostname()
def getfqdn(name: str = "") -> str: return name if name else cys_hostname()
def gethostbyname(hostname: str) -> str:
    try: return cys_resolve(hostname, False)
    except OSError: raise gaierror("[Errno 11001] getaddrinfo failed")
# (family, type, proto, canonical name, (host, port)) for the first address
def getaddrinfo(host: str, port: int, family: int = 0, type: int = 1, proto: int = 0, flags: int = 0) -> list[(int, int, int, str, (str, int))]:
    six = family == AF_INET6
    try: return [(AF_INET6 if six else AF_INET, type, proto, "", (cys_resolve(host, six), port))]
    except OSError: raise gaierror("[Errno 11001] getaddrinfo failed")
def inet_aton(ip_string: str) -> list[u8]:
    p = ip_string.split(".")
    if len(p) != 4 or any(not x.isdigit() or int(x) > 255 for x in p): raise OSError("illegal IP address string passed to inet_aton")
    return [u8(int(x)) for x in p]
def inet_ntoa(packed_ip: list[u8]) -> str:
    if len(packed_ip) != 4: raise OSError("packed IP wrong length")
    return ".".join([str(int(b)) for b in packed_ip])
def inet_pton(address_family: int, ip_string: str) -> list[u8]: return inet_aton(ip_string)
def inet_ntop(address_family: int, packed_ip: list[u8]) -> str: return inet_ntoa(packed_ip)
def htons(x: int) -> int: return (x & 255) << 8 | x >> 8 & 255
def ntohs(x: int) -> int: return htons(x)
def htonl(x: int) -> int: return (x & 255) << 24 | (x >> 8 & 255) << 16 | (x >> 16 & 255) << 8 | x >> 24 & 255
def ntohl(x: int) -> int: return htonl(x)
