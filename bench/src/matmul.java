class matmul { static double[][] mul(double[][] a, double[][] b, int n) { double[][] c = new double[n][n];
    for (int i = 0; i < n; i++) for (int k = 0; k < n; k++) { double x = a[i][k]; double[] ci = c[i], bk = b[k]; for (int j = 0; j < n; j++) ci[j] += x * bk[j]; } return c; }
  public static void main(String[] z) { int n = 700; double[][] a = new double[n][n], b = new double[n][n]; for (int i = 0; i < n; i++) for (int j = 0; j < n; j++) { a[i][j] = i * j % 7; b[i][j] = i + j; }
    double[][] c = mul(a, b, n); double s = 0; for (int i = 0; i < n; i++) s += c[i][i]; System.out.printf(java.util.Locale.ROOT, "%.1f%n", s); } }
