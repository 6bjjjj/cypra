let seed = 42; const m = new Map(); for (let i = 0; i < 5000000; i++) { seed = (Math.imul(seed, 1103515245) + 12345) & 0x7fffffff; const w = "w" + seed % 50000; m.set(w, (m.get(w) ?? 0) + 1); }
const top = [...m].sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1)).slice(0, 3); console.log(m.size + " [" + top.map(([k, v]) => `('${k}', ${v})`).join(", ") + "]");
