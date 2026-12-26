# HTTP for people, with the names of Python's requests but without Python: http and https over the module http.
#
#     import requests
#     r = requests.get("https://api.example.com/items", params={"q": "tea & milk"}, headers={"X-Key": "1"}, timeout=10)
#     r.raise_for_status()
#     for item in r.json()["items"]: print(item["name"], item["price"] * 2)
#
#     r = requests.post(url, json={"name": "Ali", "tags": ["a", "b"], "age": 30})
#     with requests.Session() as s:                       # keeps connections open: much faster for many requests
#         s.headers.update({"Authorization": "Bearer ..."})
#         try: s.get(url)
#         except requests.exceptions.RequestException as e: print(e)
#
#     with requests.get(url, stream=True) as r:           # reads the body while the server still sends it
#         for line in r.iter_lines(): print(line.decode())
#
# r.json() returns a json.Value, which can be indexed, iterated, compared and calculated with like the data in Python.
# Differences from Python: the timeout is 30 seconds unless given; `data` is a dict, text or bytes; auth is a pair (user, password);
# there are no cookies kept in a session, no files=, proxies= or hooks. Everything that fails is a RequestException.

import http as _http, json as _json, net as _net, base64 as _base64
from requests.exceptions import RequestException, HTTPError, ConnectionError, SSLError, Timeout, TooManyRedirects, InvalidURL, InvalidSchema, MissingSchema
import requests.exceptions as exceptions

type Response = _http.Response

class Session:
    headers: _http.Headers = _http.Headers([("User-Agent", "cypra-requests/0.1"), ("Accept", "*/*")])
    params: dict[str, str] = {}
    auth: (str, str)? = None
    verify: bool = True
    max_redirects: int = 30
    _http: _http.Session = _http.Session()

    def request(self, method: str, url: str, params=_Nothing(), data=b"", json=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None,
                auth: (str, str)? = None, allow_redirects: bool = True, verify: bool? = None, stream: bool = False) -> _http.Response:
        h: dict[str, str] = {}
        for k, v in self.headers.items(): h[k] = v
        who = auth ?? self.auth
        if who is not None: h["Authorization"] = "Basic " + _base64.b64encode(f"{who[0]}:{who[1]}").decode()
        for k, v in headers.items(): h[k] = v
        q = self.params.copy()
        if not isinstance(params, _Nothing):
            for k, v in params.items(): q[str(k)] = str(v)
        body = ""
        if not isinstance(json, _Nothing): body = _json.dumps(json)
        self._http.max_redirects = self.max_redirects
        self._http.verify = verify ?? self.verify
        try: return self._http.request(method, url, q, data, body, h, timeout, allow_redirects, stream)
        except _net.TimeoutError as e: raise Timeout(f"{url}: timed out")
        except _net.TLSError as e: raise SSLError(e.message)
        except _http.HTTPError as e:
            if "redirects" in e.message: raise TooManyRedirects(e.message)
            raise RequestException(e.message)
        except OSError as e: raise ConnectionError(e.message)
        except ValueError as e:
            if "only http" in e.message: raise InvalidSchema(e.message)
            if "no scheme" in e.message: raise MissingSchema(e.message)
            raise InvalidURL(e.message)

    def get(self, url: str, params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, allow_redirects: bool = True, verify: bool? = None, stream: bool = False) -> _http.Response:
        return self.request("GET", url, params, headers=headers, timeout=timeout, auth=auth, allow_redirects=allow_redirects, verify=verify, stream=stream)
    def head(self, url: str, params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, allow_redirects: bool = False, verify: bool? = None) -> _http.Response:
        return self.request("HEAD", url, params, headers=headers, timeout=timeout, auth=auth, allow_redirects=allow_redirects, verify=verify)
    def options(self, url: str, headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, verify: bool? = None) -> _http.Response:
        return self.request("OPTIONS", url, headers=headers, timeout=timeout, auth=auth, verify=verify)
    def delete(self, url: str, params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, verify: bool? = None) -> _http.Response:
        return self.request("DELETE", url, params, headers=headers, timeout=timeout, auth=auth, verify=verify)
    def post(self, url: str, data=b"", json=_Nothing(), params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, verify: bool? = None, stream: bool = False) -> _http.Response:
        return self.request("POST", url, params, data, json, headers, timeout, auth, verify=verify, stream=stream)
    def put(self, url: str, data=b"", json=_Nothing(), params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, verify: bool? = None) -> _http.Response:
        return self.request("PUT", url, params, data, json, headers, timeout, auth, verify=verify)
    def patch(self, url: str, data=b"", json=_Nothing(), params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, verify: bool? = None) -> _http.Response:
        return self.request("PATCH", url, params, data, json, headers, timeout, auth, verify=verify)
    def close(self): self._http.close()
    def __enter__(self) -> Session: return self
    def __exit__(self): self.close()

struct _Nothing: pass

# One request on a connection of its own; the arguments are those of Session.request.
def request(method: str, url: str, params=_Nothing(), data=b"", json=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None,
            auth: (str, str)? = None, allow_redirects: bool = True, verify: bool = True, stream: bool = False) -> _http.Response:
    with Session() as s: return s.request(method, url, params, data, json, headers, timeout, auth, allow_redirects, verify, stream)
def get(url: str, params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, allow_redirects: bool = True, verify: bool = True, stream: bool = False) -> _http.Response:
    return request("GET", url, params, headers=headers, timeout=timeout, auth=auth, allow_redirects=allow_redirects, verify=verify, stream=stream)
def head(url: str, params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, allow_redirects: bool = False, verify: bool = True) -> _http.Response:
    return request("HEAD", url, params, headers=headers, timeout=timeout, auth=auth, allow_redirects=allow_redirects, verify=verify)
def options(url: str, headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, verify: bool = True) -> _http.Response:
    return request("OPTIONS", url, headers=headers, timeout=timeout, auth=auth, verify=verify)
def delete(url: str, params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, verify: bool = True) -> _http.Response:
    return request("DELETE", url, params, headers=headers, timeout=timeout, auth=auth, verify=verify)
def post(url: str, data=b"", json=_Nothing(), params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, verify: bool = True, stream: bool = False) -> _http.Response:
    return request("POST", url, params, data, json, headers, timeout, auth, verify=verify, stream=stream)
def put(url: str, data=b"", json=_Nothing(), params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, verify: bool = True) -> _http.Response:
    return request("PUT", url, params, data, json, headers, timeout, auth, verify=verify)
def patch(url: str, data=b"", json=_Nothing(), params=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None, auth: (str, str)? = None, verify: bool = True) -> _http.Response:
    return request("PATCH", url, params, data, json, headers, timeout, auth, verify=verify)
