import requests, json, time

t = time.perf_counter()
r = requests.get("https://example.com", timeout=20)
print(r.status_code, r.headers["Content-Type"], len(r.text))

s = requests.Session()
s.headers.update({"X-Lang": "cypra"})
r = s.post("https://httpbin.org/post", json={"name": "Zürich", "nums": [1, 2, 3], "ok": True}, params={"q": "a & b"}, timeout=30)
print(r.status_code, r.ok)
if r.ok:
    data = r.json()
    print(data["json"], data["args"], data["headers"]["X-Lang"])
    nums = data["json"]["nums"]
    print(sum(int(n) for n in nums) * 2, nums[0] + 5, data["json"]["name"] == "Zürich")
try: requests.get("https://no-such-host.invalid/", timeout=5)
except requests.ConnectionError as e: print("error kind:", type(e).__name__)
print(f"{time.perf_counter() - t:.1f} s")
def fetch(url: str) -> str:
    try:
        r = requests.get(url, timeout=20)
        r.raise_for_status()
        return "ok"
    except requests.exceptions.HTTPError as e: return f"http {e.response.status_code} {e}"
    except (requests.ConnectionError, requests.Timeout) as e: return "no connection: " + type(e).__name__
    except requests.RequestException as e: return type(e).__name__
print(fetch("https://github.com/this-page/does-not/exist-at-all"))
print(fetch("https://wrong.host.badssl.com/"), fetch("ftp://x"))
