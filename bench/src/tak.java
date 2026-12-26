class tak { static long tak(long x, long y, long z) { return y >= x ? z : tak(tak(x - 1, y, z), tak(y - 1, z, x), tak(z - 1, x, y)); }
  public static void main(String[] a) { long s = 0; for (int n = 20; n < 31; n++) s += tak(n, 16, 8); System.out.println(s); } }
