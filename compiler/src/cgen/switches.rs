//! CYPRA_OFF=nest,blocks switches single optimisations off, for tests: when a program computes something wrong, the one that is to blame is found at once.
//! nest: tests in front of loops. blocks: loops without tests, block by block. sums: sums tested once. ranges: what is known about numbers.
//! inline: small functions in the place of their calls. fuse: several passes over a tree in one. views: parts of lists without a copy.
//! parts: loops over parts of lists without a copy. inverse: one division in front of a loop instead of many in it.
//! top: variables of the module as those of a function. simple: lists that are only appended to another one.
//! narrow: whole numbers of 32 bits in blocks. tuples: tuple variables taken apart. spans: ranges in variables without a list.
//! pieces: lists of texts that are filled and joined become the text. skip: loops over characters look at 16 at once. tables: sets of texts that never
//! tails: sums of a function that calls itself in a loop.
//! dots: many sums of products at once.
//! counts: `n = 0` in front of loops over lists, n += 1 in them.
//! under: loops for the least element so far leave out rounds that do nothing.
//! choose: conditions that no processor can guess select values without a jump.
//! lone: large texts and lists of fields and variables go back when others take their place.
//! once: d[k] = d.get(k, 0) + 1 puts a new key into the table with the look-up that did not find it.
//! crc: CRCs that are written bit by bit take many bytes at once. turns: loops over `a[i % 8]` do eight rounds in one.
use std::sync::OnceLock;

pub fn off(name: &str) -> bool {
    static OFF: OnceLock<Vec<String>> = OnceLock::new();
    OFF.get_or_init(|| std::env::var("CYPRA_OFF").map(|v| v.split(',').map(str::to_string).collect()).unwrap_or_default()).iter().any(|x| x == name)
}
