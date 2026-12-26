"""Writes input.csv, the table of csv_stats (deterministic: the same bytes on every run).

usage: python gen.py [rows]      (default 250000 rows, about 33 MB)

Python's csv module writes it (QUOTE_MINIMAL, lines end with \\n): fields with commas, quotes or line breaks are quoted,
quotes inside are doubled, and some notes span several lines. Columns: id, name, email, city, age, score, amount,
quantity, date, active, tags, note; age and score have empty (missing) values. The numbers are integers or multiples of
1/4 (score) and 1/8 (amount), so every sum and every sum of squares of a column is exact in a double (for up to 250000
rows): Python's compensated sum() and a plain loop give the same bits, and the statistics print the same in every
language."""
import csv, io, os, random, sys

HERE = os.path.dirname(os.path.abspath(__file__))
rng = random.Random(1001)

FIRST = ("Ali Omar Zaid Sara Huda Noor Layla Hassan Hussein Karim Yusuf Maryam Fatima Ahmed Mustafa Rana Dina Samir Tariq "
         "Lina Jana Adam Rami Salma Hadi Nadia Amir Basma Firas Ghada John Emma Liam Olivia Noah Ava Lucas Mia Ethan Zoe").split()
LAST = ("Hassan Ali Khalil Haddad Mansour Saleh Jaber Nasser Karimi Rahman Aziz Darwish Faraj Habib Ibrahim Jamil Kassem "
        "Mahdi Najjar Qasim Rashid Sabri Taha Wahab Yasin Zaki Smith Jones Brown Taylor Wilson Davies Evans O'Brien").split()
CITIES = ["Baghdad", "Basra", "Mosul", "Erbil", "Najaf", "Karbala", "Kirkuk", "Hilla", "Ramadi", "Samarra", "Kut",
          "Amarah", "Duhok", "Sulaymaniyah", "Fallujah", "Nasiriyah", "Diwaniyah", "Baqubah", "Tikrit", "Zakho",
          "New York", "London", "Paris", "Berlin", "Istanbul", "Cairo", "Amman", "Beirut", "Dubai", "Doha",
          "Washington, D.C.", "Tokyo", "Toronto", "Madrid", "Rome", "Oslo", "Vienna", "Prague", "Lisbon", "Athens"]
TAGS = "red green blue express gift bulk sale new vip returned online store".split()
WORDS = ("ok delivered pending refund late on time damaged box call back customer asked for invoice paid cash card "
         "gift wrap fragile urgent second order discount applied address changed left at door signed").split()


def note():
    r = rng.random()
    if r < 0.12:
        return ""
    if r < 0.25:
        return rng.choice(["ok", "delivered", "pending", "paid cash", "refund"])
    words = [rng.choice(WORDS) for _ in range(rng.randint(2, 12))]
    text = " ".join(words)
    r = rng.random()
    if r < 0.25:
        k = rng.randint(1, len(words) - 1)
        text = " ".join(words[:k]) + ", " + " ".join(words[k:])
    elif r < 0.30:
        text = f'customer said "{text}"'
    elif r < 0.33:
        text = text.replace(" ", "\n", 1)
    return text


def name():
    first, last = rng.choice(FIRST), rng.choice(LAST)
    r = rng.random()
    if r < 0.2:
        return f"{last}, {first}"
    if r < 0.23:
        return f'{first} "{rng.choice(FIRST)}" {last}'
    return f"{first} {last}"


def number_text(x):
    return repr(x)


def main():
    rows = int(sys.argv[1]) if len(sys.argv) > 1 else 250000
    if rows > 250000:
        sys.exit("more than 250000 rows: the sums of squares of id would no longer be exact")
    out = io.StringIO()
    w = csv.writer(out, lineterminator="\n")
    w.writerow(["id", "name", "email", "city", "age", "score", "amount", "quantity", "date", "active", "tags", "note"])
    for i in range(rows):
        age = "" if rng.random() < 0.03 else str(rng.randint(18, 90))
        score = "" if rng.random() < 0.05 else number_text(rng.randint(0, 400) / 4)
        amount = number_text(rng.randint(-4000, 40000) / 8)
        date = f"{rng.randint(2019, 2026)}-{rng.randint(1, 12):02d}-{rng.randint(1, 28):02d}"
        person = name()
        email = person.replace('"', "").replace(",", "").replace(" ", ".").replace("'", "").lower() + f"{rng.randint(1, 999)}@example.com"
        quantity = str(rng.randint(1, 100))
        tags = ",".join(rng.sample(TAGS, rng.randint(0, 3)))
        w.writerow([i + 1, person, email, rng.choice(CITIES), age, score, amount, quantity, date, rng.choice(["true", "false"]),
                    tags, note()])
    text = out.getvalue()
    with open(os.path.join(HERE, "input.csv"), "w", encoding="ascii", newline="\n") as f:
        f.write(text)
    print(f"input.csv: {len(text)} bytes, {rows} rows")


if __name__ == "__main__":
    main()
