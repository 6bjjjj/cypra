import java.util.*;
class sortf { record P(long k, double x) {}
  public static void main(String[] a) { long seed = 7; double[] xs = new double[5000000]; for (int i = 0; i < xs.length; i++) { seed = (seed * 1103515245L + 12345) % 2147483648L; xs[i] = seed / 2147483648.0; }
    double[] ys = xs.clone(); Arrays.sort(ys); List<P> ps = new ArrayList<>(); for (int i = 0; i < 1000000; i++) ps.add(new P((long) (xs[i] * 1000), xs[i]));
    ps.sort((p, q) -> p.k != q.k ? Long.compare(p.k, q.k) : Double.compare(q.x, p.x));
    System.out.printf(Locale.ROOT, "%.9f %.9f %.9f %.9f%n", ys[0], ys[2500000], ps.get(10).x, ps.get(ps.size() - 1).x); } }
