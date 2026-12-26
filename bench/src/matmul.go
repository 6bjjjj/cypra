package main
import "fmt"
func matmul(a, b [][]float64, n int) [][]float64 { c := make([][]float64, n); for i := range c { c[i] = make([]float64, n) }
	for i := 0; i < n; i++ { for k := 0; k < n; k++ { x := a[i][k]; ci, bk := c[i], b[k]; for j := 0; j < n; j++ { ci[j] += x * bk[j] } } }
	return c }
func main() { n := 700; a, b := make([][]float64, n), make([][]float64, n)
	for i := 0; i < n; i++ { a[i], b[i] = make([]float64, n), make([]float64, n); for j := 0; j < n; j++ { a[i][j] = float64(i * j % 7); b[i][j] = float64(i + j) } }
	c := matmul(a, b, n); s := 0.0; for i := 0; i < n; i++ { s += c[i][i] }; fmt.Printf("%.1f\n", s) }
