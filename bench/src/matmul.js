function matmul(a, b, n) { const c = Array.from({ length: n }, () => new Float64Array(n));
  for (let i = 0; i < n; i++) for (let k = 0; k < n; k++) { const x = a[i][k], ci = c[i], bk = b[k]; for (let j = 0; j < n; j++) ci[j] += x * bk[j]; } return c; }
const n = 700, a = Array.from({ length: n }, (_, i) => Float64Array.from({ length: n }, (_, j) => i * j % 7)), b = Array.from({ length: n }, (_, i) => Float64Array.from({ length: n }, (_, j) => i + j));
const c = matmul(a, b, n); let s = 0; for (let i = 0; i < n; i++) s += c[i][i]; console.log(s.toFixed(1));
