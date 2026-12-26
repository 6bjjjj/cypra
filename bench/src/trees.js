class Tree { constructor(l, r) { this.left = l; this.right = r; } }
function make(d) { return d === 0 ? new Tree(null, null) : new Tree(make(d - 1), make(d - 1)); }
function check(t) { return t.left === null ? 1 : 1 + check(t.left) + check(t.right); }
const n = 18; console.log("stretch", check(make(n + 1))); const long = make(n);
for (let d = 4; d <= n; d += 4) { const it = 1 << (n - d + 4); let c = 0; for (let i = 0; i < it; i++) c += check(make(d)); console.log(it, d, c); }
console.log("long", check(long));
