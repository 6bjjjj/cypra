# A large text built from f-strings and joins, then split up again and parsed back: str.join, f-string formats,
# split on a character and on white space, int() and float() of the pieces, replace, upper and count.

FIRST = ["Ali", "Sara", "Omar", "Noor", "Zaid", "Huda", "Karim", "Layla",
         "Yusuf", "Mariam", "Hassan", "Fatima", "Ahmed", "Zainab", "Mustafa", "Rana"]
LAST = ["Haddad", "Najjar", "Khalil", "Saleh", "Mansour", "Jaber", "Aziz", "Rahman",
        "Obeidi", "Jubouri", "Tamimi", "Dulaimi"]
CITIES = ["Baghdad", "Basra", "Mosul", "Erbil", "Najaf", "Karbala", "Kirkuk", "Sulaymaniyah",
          "Nasiriyah", "Amarah", "Ramadi", "Fallujah", "Hillah", "Kut", "Duhok", "Samarra"]
TAGS = ["new", "vip", "late", "gift", "cash", "card", "online", "local"]


class Random:
    """Park and Miller's minimal standard generator: the same numbers in every language."""

    def __init__(self, seed):
        self.state = seed

    def below(self, n):
        self.state = self.state * 48271 % 2147483647
        return self.state % n


def make_text(n, seed):
    rng = Random(seed)
    rows = []
    for i in range(n):
        first = FIRST[rng.below(len(FIRST))]
        last = LAST[rng.below(len(LAST))]
        city = CITIES[rng.below(len(CITIES))]
        age = 18 + rng.below(60)
        cents = rng.below(10_000_000)
        count = 1 + rng.below(3)
        tags = " ".join([TAGS[rng.below(len(TAGS))] for _ in range(count)])
        rows.append(f"{i:07d};{first} {last};{city};{age};{cents / 100:.2f};{tags}")
    return "\n".join(rows)


def main():
    text = make_text(800_000, 11)
    lines = text.split("\n")
    newlines = text.count("\n")
    print(f"characters={len(text)} lines={len(lines)} newlines={newlines}")

    total = 0.0
    ages = 0
    per_city = {}
    per_tag = {}
    longest = ""
    number_sum = 0
    for line in lines:
        number, name, city, age, balance, tags = line.split(";")
        total += float(balance)
        ages += int(age)
        per_city[city] = per_city.get(city, 0) + 1
        for tag in tags.split(" "):
            per_tag[tag] = per_tag.get(tag, 0) + 1
        if len(name) > len(longest):
            longest = name
        number_sum += int(number)
    print(f"total={total:.2f} mean_age={ages / len(lines):.4f} longest={longest} number_sum={number_sum}")

    words = text.split()
    initials = "".join(w[0] for w in words)
    print(f"words={len(words)} initials={len(initials)} A={initials.count('A')} digits={sum(1 for c in initials if c.isdigit())}")

    csv = text.replace(";", ",")
    upper = csv.upper()
    print(f"commas={csv.count(',')} BAGHDAD={upper.count('BAGHDAD')} VIP={upper.count('VIP')}")

    print("\n".join(f"{city:<14}{n:>8}" for city, n in sorted(per_city.items())))
    print(", ".join(f"{tag}={n}" for tag, n in sorted(per_tag.items())))


if __name__ == "__main__":
    main()
