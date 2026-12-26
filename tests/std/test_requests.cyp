import requests, http, json

def start() -> http.Server:
    app = http.Server()
    app.post("/echo", lambda req: http.json(req.text, 201))
    app.get("/headers", lambda req: http.json(json.dumps({"auth": req.headers.get("Authorization"), "x": req.headers.get("X-Lang"), "q": req.query.get("q", "")})))
    app.get("/gone", lambda req: http.text("no", 404))
    app.get("/loop", lambda req: http.redirect("/loop"))
    return app

def kind(url: str) -> str:
    try:
        r = requests.get(url, timeout=5)
        r.raise_for_status()
        return "ok"
    except requests.exceptions.HTTPError as e: return f"http {e.response.status_code}"
    except (requests.Timeout, requests.ConnectionError) as e: return type(e).__name__
    except requests.RequestException as e: return type(e).__name__

test "the interface of Python's requests":
    app = start()
    spawn app.serve_forever()
    r = requests.post(app.url + "/echo", json={"name": "Ali", "nums": [1, 2], "ok": True})
    assert r.status_code == 201 and r.ok and r.json()["name"] == "Ali" and r.json()["nums"][1] + 1 == 3
    with requests.Session() as s:
        s.headers.update({"X-Lang": "cypra"})
        s.auth = ("user", "secret")
        v = s.get(app.url + "/headers", params={"q": "a & b"}).json()
        assert v["auth"] == "Basic dXNlcjpzZWNyZXQ=" and v["x"] == "cypra" and v["q"] == "a & b"
    assert [kind(app.url + "/gone"), kind(app.url + "/loop"), kind("ftp://x"), kind("nothing"), kind("http://127.0.0.1:1/")] == ["http 404", "TooManyRedirects", "InvalidSchema", "MissingSchema", "ConnectionError"]
