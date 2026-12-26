class trees { static class Tree { Tree l, r; Tree(Tree l, Tree r) { this.l = l; this.r = r; } }
  static Tree make(int d) { return d == 0 ? new Tree(null, null) : new Tree(make(d - 1), make(d - 1)); }
  static int check(Tree t) { return t.l == null ? 1 : 1 + check(t.l) + check(t.r); }
  public static void main(String[] a) { int n = 18; System.out.println("stretch " + check(make(n + 1))); Tree lng = make(n);
    for (int d = 4; d <= n; d += 4) { int it = 1 << (n - d + 4); long c = 0; for (int i = 0; i < it; i++) c += check(make(d)); System.out.println(it + " " + d + " " + c); }
    System.out.println("long " + check(lng)); } }
