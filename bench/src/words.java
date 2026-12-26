import java.util.*;
class words { public static void main(String[] a) { long seed = 42; HashMap<String, Integer> m = new HashMap<>(); for (int i = 0; i < 5000000; i++) { seed = (seed * 1103515245L + 12345) % 2147483648L; m.merge("w" + seed % 50000, 1, Integer::sum); }
    var es = new ArrayList<>(m.entrySet()); es.sort((p, q) -> !p.getValue().equals(q.getValue()) ? q.getValue() - p.getValue() : p.getKey().compareTo(q.getKey()));
    StringJoiner s = new StringJoiner(", ", "[", "]"); for (var e : es.subList(0, 3)) s.add("('" + e.getKey() + "', " + e.getValue() + ")"); System.out.println(m.size() + " " + s); } }
