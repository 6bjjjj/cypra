package main
import ("fmt"; "slices"; "cmp")
type P struct { k int; x float64 }
func main() { seed := 7; xs := make([]float64, 0); for i := 0; i < 5000000; i++ { seed = (seed*1103515245 + 12345) % 2147483648; xs = append(xs, float64(seed)/2147483648) }
	ys := slices.Clone(xs); slices.Sort(ys); ps := make([]P, 0); for _, x := range xs[:1000000] { ps = append(ps, P{int(x * 1000), x}) }
	slices.SortStableFunc(ps, func(a, b P) int { if c := cmp.Compare(a.k, b.k); c != 0 { return c }; return cmp.Compare(-a.x, -b.x) })
	fmt.Printf("%.9f %.9f %.9f %.9f\n", ys[0], ys[2500000], ps[10].x, ps[len(ps)-1].x) }
