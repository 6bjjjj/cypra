package main
import "fmt"
type Tree struct{ l, r *Tree }
func mk(d int) *Tree { if d == 0 { return &Tree{} }; return &Tree{mk(d - 1), mk(d - 1)} }
func check(t *Tree) int { if t.l == nil { return 1 }; return 1 + check(t.l) + check(t.r) }
func main() { n := 18; fmt.Println("stretch", check(mk(n+1))); long := mk(n)
	for d := 4; d <= n; d += 4 { it := 1 << (n - d + 4); c := 0; for i := 0; i < it; i++ { c += check(mk(d)) }; fmt.Println(it, d, c) }
	fmt.Println("long", check(long)) }
