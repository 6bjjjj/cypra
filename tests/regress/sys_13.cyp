# BAD MESSAGE: the hint leads to wrong files.
# expected: a hint to use write_bytes() (and for f.read() on an "rb" file: read_bytes())
# happens:  "expected str for 'text' of write() but got list[u8]   hint: convert with str(x) or an f-string",
#           which would write the text [97, 98, 99]
with open("probe_q.bin", "wb") as f: f.write(b"abc")
