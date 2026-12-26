# csv_stats: parses a generated CSV file (input.csv) with a hand-written parser and prints statistics for every column.
# Fields may be quoted ("a, b"), with doubled quotes inside ("say ""hi""") and line breaks inside. A column whose
# non-empty values are all numbers gets count, missing, min, max, mean and standard deviation; any other column gets the
# number of distinct values, the most frequent one (equal counts: the smallest), and the shortest, longest and mean length.

import math


class CsvError(Exception):
    pass


def parse_csv(text: str) -> list[list[str]]:
    rows: list[list[str]] = []
    row: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        if text[i] == '"':
            i += 1
            parts: list[str] = []
            while True:
                j = text.find('"', i)
                if j < 0:
                    raise CsvError("unterminated quoted field")
                parts.append(text[i:j])
                if j + 1 < n and text[j + 1] == '"':
                    parts.append('"')
                    i = j + 2
                else:
                    i = j + 1
                    break
            field = "".join(parts)
        else:
            j = i
            while j < n and text[j] != "," and text[j] != "\n":
                j += 1
            field = text[i:j]
            i = j
        row.append(field)
        if i >= n or text[i] == "\n":
            rows.append(row)
            row = []
            i += 1
        elif text[i] == ",":
            i += 1
        else:
            raise CsvError(f"unexpected character after a quoted field at {i}")
    return rows


def to_numbers(values: list[str]) -> list[float] | None:
    try:
        return [float(v) for v in values]
    except ValueError:
        return None


def describe(name: str, column: list[str]) -> str:
    present = [v for v in column if v != ""]
    missing = len(column) - len(present)
    numbers = to_numbers(present)
    if numbers is not None and numbers:
        n = len(numbers)
        mean = sum(numbers) / n
        variance = sum(x * x for x in numbers) / n - mean * mean
        std = math.sqrt(max(variance, 0.0))
        return (f"{name}: numeric, count {n}, missing {missing}, min {min(numbers):.4f}, max {max(numbers):.4f}, "
                f"mean {mean:.4f}, std {std:.4f}")
    counts: dict[str, int] = {}
    for v in present:
        counts[v] = counts.get(v, 0) + 1
    top, top_count = min(counts.items(), key=lambda item: (-item[1], item[0]))
    lengths = [len(v) for v in present]
    return (f"{name}: text, count {len(present)}, missing {missing}, distinct {len(counts)}, top [{top}] x {top_count}, "
            f"length {min(lengths)}..{max(lengths)}, mean length {sum(lengths) / len(lengths):.3f}")


def main():
    with open("input.csv", encoding="utf-8") as f:
        text = f.read()
    rows = parse_csv(text)
    header, data = rows[0], rows[1:]
    for k, row in enumerate(data):
        if len(row) != len(header):
            raise CsvError(f"row {k + 1} has {len(row)} fields, the header {len(header)}")
    print(f"{len(data)} rows, {len(header)} columns")
    for j, name in enumerate(header):
        print(describe(name, [row[j] for row in data]))


if __name__ == "__main__":
    main()
