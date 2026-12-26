# What the functions of urllib.request raise.
import http as _http

class URLError(OSError):
    reason: str = ""
    def __str__(self) -> str: return f"<urlopen error {self.reason}>"
# The server answered with a status that says no; it can be read like the answer.
class HTTPError(URLError):
    code: int = 0
    url: str = ""
    msg: str = ""
    headers: _http.Headers = _http.Headers()
    _body: list[u8] = []
    @property
    def status(self) -> int: return self.code
    def read(self) -> list[u8]: return self._body
    def geturl(self) -> str: return self.url
    def info(self) -> _http.Headers: return self.headers
    def close(self): pass
    def __str__(self) -> str: return f"HTTP Error {self.code}: {self.msg}"
class ContentTooShortError(URLError): pass
