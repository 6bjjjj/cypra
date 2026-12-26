function tak(x, y, z) { return y >= x ? z : tak(tak(x - 1, y, z), tak(y - 1, z, x), tak(z - 1, x, y)); }
let s = 0; for (let n = 20; n < 31; n++) s += tak(n, 16, 8); console.log(s);
