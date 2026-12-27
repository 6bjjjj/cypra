T = ["ab", "cd"]
class Base:
    def __init__(self, name: str):
        self.name = name
        self.next: Base? = None
        self.data: list[list[int]] = []
    def run(self, k: int) -> int: return k
ALL: list[Base] = []
class K0(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make0(d: list[list[int]]) -> Base:
    b = K0("k", [list(r) for r in d])
    b.next = None
    return b
G0 = make0([[1]])
class K1(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make1(d: list[list[int]]) -> Base:
    b = K1("k", [list(r) for r in d])
    b.next = make0(d)
    return b
G1 = make1([[1]])
class K2(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make2(d: list[list[int]]) -> Base:
    b = K2("k", [list(r) for r in d])
    b.next = make1(d)
    return b
G2 = make2([[1]])
class K3(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make3(d: list[list[int]]) -> Base:
    b = K3("k", [list(r) for r in d])
    b.next = make2(d)
    return b
G3 = make3([[1]])
class K4(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make4(d: list[list[int]]) -> Base:
    b = K4("k", [list(r) for r in d])
    b.next = make3(d)
    return b
G4 = make4([[1]])
class K5(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make5(d: list[list[int]]) -> Base:
    b = K5("k", [list(r) for r in d])
    b.next = make4(d)
    return b
G5 = make5([[1]])
class K6(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make6(d: list[list[int]]) -> Base:
    b = K6("k", [list(r) for r in d])
    b.next = make5(d)
    return b
G6 = make6([[1]])
class K7(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make7(d: list[list[int]]) -> Base:
    b = K7("k", [list(r) for r in d])
    b.next = make6(d)
    return b
G7 = make7([[1]])
class K8(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make8(d: list[list[int]]) -> Base:
    b = K8("k", [list(r) for r in d])
    b.next = None
    return b
G8 = make8([[1]])
class K9(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make9(d: list[list[int]]) -> Base:
    b = K9("k", [list(r) for r in d])
    b.next = make8(d)
    return b
G9 = make9([[1]])
class K10(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make10(d: list[list[int]]) -> Base:
    b = K10("k", [list(r) for r in d])
    b.next = make9(d)
    return b
G10 = make10([[1]])
class K11(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make11(d: list[list[int]]) -> Base:
    b = K11("k", [list(r) for r in d])
    b.next = make10(d)
    return b
G11 = make11([[1]])
class K12(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make12(d: list[list[int]]) -> Base:
    b = K12("k", [list(r) for r in d])
    b.next = make11(d)
    return b
G12 = make12([[1]])
class K13(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make13(d: list[list[int]]) -> Base:
    b = K13("k", [list(r) for r in d])
    b.next = make12(d)
    return b
G13 = make13([[1]])
class K14(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make14(d: list[list[int]]) -> Base:
    b = K14("k", [list(r) for r in d])
    b.next = make13(d)
    return b
G14 = make14([[1]])
class K15(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make15(d: list[list[int]]) -> Base:
    b = K15("k", [list(r) for r in d])
    b.next = make14(d)
    return b
G15 = make15([[1]])
class K16(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make16(d: list[list[int]]) -> Base:
    b = K16("k", [list(r) for r in d])
    b.next = None
    return b
G16 = make16([[1]])
class K17(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make17(d: list[list[int]]) -> Base:
    b = K17("k", [list(r) for r in d])
    b.next = make16(d)
    return b
G17 = make17([[1]])
class K18(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make18(d: list[list[int]]) -> Base:
    b = K18("k", [list(r) for r in d])
    b.next = make17(d)
    return b
G18 = make18([[1]])
class K19(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make19(d: list[list[int]]) -> Base:
    b = K19("k", [list(r) for r in d])
    b.next = make18(d)
    return b
G19 = make19([[1]])
class K20(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make20(d: list[list[int]]) -> Base:
    b = K20("k", [list(r) for r in d])
    b.next = make19(d)
    return b
G20 = make20([[1]])
class K21(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make21(d: list[list[int]]) -> Base:
    b = K21("k", [list(r) for r in d])
    b.next = make20(d)
    return b
G21 = make21([[1]])
class K22(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make22(d: list[list[int]]) -> Base:
    b = K22("k", [list(r) for r in d])
    b.next = make21(d)
    return b
G22 = make22([[1]])
class K23(Base):
    def __init__(self, name: str, d: list[list[int]]):
        super().__init__(name)
        self.data = d
        ALL.append(self)
    def run(self, k: int) -> int:
        self.data.append([k])
        if self.next is not None: return self.next.run(k + 1)
        return k
def make23(d: list[list[int]]) -> Base:
    b = K23("k", [list(r) for r in d])
    b.next = make22(d)
    return b
G23 = make23([[1]])
def work(k: int) -> int: return len(T) + k
def main():
    ts = [spawn work(k) for k in range(3)]
    print(sum(b.run(1) for b in ALL), [t.join() for t in ts])
main()
