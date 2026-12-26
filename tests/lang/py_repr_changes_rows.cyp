# Showing an object may change the list that the loop walks over, also when another object is shown that contains it
from dataclasses import dataclass

class Seat:
    no: int
    def __init__(self, no: int) -> None:
        self.no = no
    def __repr__(self) -> str:
        for r in rows:
            if self.no % 3 == 0 and len(r.seats) < 9:
                r.seats.append(Seat(self.no + 1))
            elif self.no == 13:
                r.seats.clear()
        return f"s{self.no}"

@dataclass
class Row:
    seats: list[Seat]
    shown: int = 0

rows: list[Row] = [Row([Seat(3), Seat(5)]), Row([Seat(6)])]

def look(r: Row) -> int:
    n = 0
    for s in r.seats:
        s.no += 0
        if n < 4:
            print(n, f"{r!r}")
            r.shown += 1
        n += 1
    return n

print(look(rows[0]), look(rows[1]))
rows[1].seats.append(Seat(12))
rows[1].seats.append(Seat(13))
rows[1].seats.append(Seat(14))
print([rows[1]], len(rows[0].seats), len(rows[1].seats))
