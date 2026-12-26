# The exceptions of the module requests.
from http import RequestException, HTTPError
class ConnectionError(RequestException): pass
class SSLError(ConnectionError): pass
class Timeout(RequestException): pass
class TooManyRedirects(RequestException): pass
class InvalidURL(RequestException): pass
class InvalidSchema(InvalidURL): pass
class MissingSchema(InvalidURL): pass
