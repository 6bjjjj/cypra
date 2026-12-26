package main
import ("fmt"; "sort"; "strconv")
func main() { seed := 42; m := map[string]int{}; for i := 0; i < 5000000; i++ { seed = (seed*1103515245 + 12345) % 2147483648; m["w"+strconv.Itoa(seed%50000)]++ }
	ks := make([]string, 0, len(m)); for k := range m { ks = append(ks, k) }
	sort.Slice(ks, func(a, b int) bool { if m[ks[a]] != m[ks[b]] { return m[ks[a]] > m[ks[b]] }; return ks[a] < ks[b] })
	fmt.Printf("%d [('%s', %d), ('%s', %d), ('%s', %d)]\n", len(m), ks[0], m[ks[0]], ks[1], m[ks[1]], ks[2], m[ks[2]]) }
