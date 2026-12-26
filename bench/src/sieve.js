const n = 50000000, flags = new Uint8Array(n + 1).fill(1); let count = 0;
function run() { for (let i = 2; i <= n; i++) if (flags[i]) { count++; for (let j = i * i; j <= n; j += i) flags[j] = 0; } }
run(); console.log(count);
