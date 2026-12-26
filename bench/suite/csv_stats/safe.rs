// csv_stats: parses a generated CSV file (input.csv) with a hand-written parser and prints statistics for every column
// (safe Rust, standard library only).
// Fields may be quoted ("a, b"), with doubled quotes inside ("say ""hi""") and line breaks inside. A column whose
// non-empty values are all numbers gets count, missing, min, max, mean and standard deviation; any other column gets the
// number of distinct values, the most frequent one (equal counts: the smallest), and the shortest, longest and mean length.
use std::collections::HashMap;
use std::fs;

fn parse_csv(text: &str) -> Result<Vec<Vec<String>>, String> {
    let bytes = text.as_bytes();
    let n = bytes.len();
    let mut rows = Vec::new();
    let mut row = Vec::new();
    let mut i = 0;
    while i < n {
        let field = if bytes[i] == b'"' {
            i += 1;
            let mut field = String::new();
            loop {
                let j = match text[i..].find('"') {
                    Some(k) => i + k,
                    None => return Err("unterminated quoted field".to_string()),
                };
                field.push_str(&text[i..j]);
                if j + 1 < n && bytes[j + 1] == b'"' {
                    field.push('"');
                    i = j + 2;
                } else {
                    i = j + 1;
                    break;
                }
            }
            field
        } else {
            let mut j = i;
            while j < n && bytes[j] != b',' && bytes[j] != b'\n' {
                j += 1;
            }
            let field = text[i..j].to_string();
            i = j;
            field
        };
        row.push(field);
        if i >= n || bytes[i] == b'\n' {
            rows.push(std::mem::take(&mut row));
            i += 1;
        } else if bytes[i] == b',' {
            i += 1;
        } else {
            return Err(format!("unexpected character after a quoted field at {}", i));
        }
    }
    Ok(rows)
}

fn describe(name: &str, column: &[&str]) -> String {
    let present: Vec<&str> = column.iter().copied().filter(|v| !v.is_empty()).collect();
    let missing = column.len() - present.len();
    let numbers: Option<Vec<f64>> = present.iter().map(|v| v.parse::<f64>().ok()).collect();
    if let Some(numbers) = numbers.filter(|numbers| !numbers.is_empty()) {
        let n = numbers.len() as f64;
        let mean = numbers.iter().sum::<f64>() / n;
        let variance = numbers.iter().map(|x| x * x).sum::<f64>() / n - mean * mean;
        let std = variance.max(0.0).sqrt();
        let min = numbers.iter().copied().fold(f64::INFINITY, f64::min);
        let max = numbers.iter().copied().fold(f64::NEG_INFINITY, f64::max);
        return format!(
            "{}: numeric, count {}, missing {}, min {:.4}, max {:.4}, mean {:.4}, std {:.4}",
            name,
            numbers.len(),
            missing,
            min,
            max,
            mean,
            std
        );
    }
    let mut counts: HashMap<&str, usize> = HashMap::new();
    for v in &present {
        *counts.entry(v).or_insert(0) += 1;
    }
    let (top, top_count) = counts
        .iter()
        .min_by(|a, b| b.1.cmp(a.1).then(a.0.cmp(b.0)))
        .map(|(v, c)| (*v, *c))
        .unwrap_or(("", 0));
    let shortest = present.iter().map(|v| v.len()).min().unwrap_or(0);
    let longest = present.iter().map(|v| v.len()).max().unwrap_or(0);
    let total: usize = present.iter().map(|v| v.len()).sum();
    format!(
        "{}: text, count {}, missing {}, distinct {}, top [{}] x {}, length {}..{}, mean length {:.3}",
        name,
        present.len(),
        missing,
        counts.len(),
        top,
        top_count,
        shortest,
        longest,
        total as f64 / present.len() as f64
    )
}

fn main() -> Result<(), String> {
    let text = fs::read_to_string("input.csv").map_err(|e| format!("cannot read input.csv: {}", e))?;
    let rows = parse_csv(&text)?;
    let (header, data) = rows.split_first().ok_or("empty file")?;
    for (k, row) in data.iter().enumerate() {
        if row.len() != header.len() {
            return Err(format!("row {} has {} fields, the header {}", k + 1, row.len(), header.len()));
        }
    }
    println!("{} rows, {} columns", data.len(), header.len());
    for (j, name) in header.iter().enumerate() {
        let column: Vec<&str> = data.iter().map(|row| row[j].as_str()).collect();
        println!("{}", describe(name, &column));
    }
    Ok(())
}
