package main
import "fmt"
func tak(x, y, z int) int { if y >= x { return z }; return tak(tak(x-1, y, z), tak(y-1, z, x), tak(z-1, x, y)) }
func main() { s := 0; for n := 20; n < 31; n++ { s += tak(n, 16, 8) }; fmt.Println(s) }
