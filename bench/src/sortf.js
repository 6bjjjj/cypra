let seed = 7; const xs = new Float64Array(5000000); for (let i = 0; i < 5000000; i++) { seed = (Math.imul(seed, 1103515245) + 12345) & 0x7fffffff; xs[i] = seed / 2147483648; }
const ys = xs.slice().sort(); const ps = Array.from(xs.subarray(0, 1000000), x => [Math.trunc(x * 1000), x]).sort((p, q) => p[0] - q[0] || q[1] - p[1]);
console.log([ys[0], ys[2500000], ps[10][1], ps[ps.length - 1][1]].map(v => v.toFixed(9)).join(" "));
