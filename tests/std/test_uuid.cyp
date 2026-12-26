import uuid
from uuid import UUID

extern def cys_time_now() -> float
extern def cys_sleep(seconds: float)

def fails(f: fn() -> None) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "no error"

test "text and bytes":
    s = "12345678-1234-5678-9abc-def012345678"
    u = UUID(s)
    assert str(u) == s and u.hex == s.replace("-", "") and repr(u) == f"UUID('{s}')" and u.urn == "urn:uuid:" + s
    assert UUID("{" + s.upper() + "}") == u and UUID(u.hex) == u and UUID(u.urn) == u
    assert uuid.from_bytes(u.bytes) == u and u.bytes[:3] == [0x12, 0x34, 0x56] and u.bytes[15] == 0x78
    assert UUID("00000000-0000-0000-0000-000000000001") < u and {u: 1}[UUID(s)] == 1 and u.version == 5
    for bad in ["", "123", s + "0", s.replace("9", "g")]:
        assert fails(lambda: print(UUID(bad))) == "ValueError: badly formed hexadecimal UUID string"
    assert fails(lambda: print(uuid.from_bytes(b"abc"))).startswith("ValueError")

test "named":
    assert str(uuid.uuid5(uuid.NAMESPACE_DNS, "python.org")) == "886313e1-3b8a-5372-9b90-0c9aee199e5d"
    assert str(uuid.uuid3(uuid.NAMESPACE_DNS, "python.org")) == "6fa459ea-ee8a-3ca4-894e-db77e160355e"
    assert uuid.uuid5(uuid.NAMESPACE_URL, "x") != uuid.uuid5(uuid.NAMESPACE_OID, "x")

test "random and time based":
    ids = {uuid.uuid4() for _ in range(2000)}
    assert len(ids) == 2000 and all(i.version == 4 and i.hex[16] in "89ab" for i in ids)
    now = cys_time_now()
    assert uuid.uuid1().version == 1 and abs((uuid.uuid1().time - 0x01B21DD213814000) / 1e7 - now) < 60 and uuid.uuid1() != uuid.uuid1()
    a = uuid.uuid7()
    cys_sleep(0.01)
    assert a.version == 7 and a < uuid.uuid7() and abs(a.time / 1000 - now) < 60 and UUID("12345678-1234-5678-1234-567812345678").time == 466142576285865592
