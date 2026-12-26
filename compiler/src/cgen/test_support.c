static bool bg_test(CyS name, void (*fn)(void)) {
  CyHandler h;
  if (CY_TRY(h)) {
    fn();
    CY_POP(h);
    cy_out("  ok    ", 8); cy_out(CY_S_DATA(name), cy_s_size(name)); cy_out("\n", 1);
    return true;
  }
  CyExc* e = h.exc;
  cy_out("  FAIL  ", 8); cy_out(CY_S_DATA(name), cy_s_size(name));
  CySB sb; cy_sb_init(&sb);
  cy_sb_lit(&sb, "\n        ", 9);
  if (e->loc) { cy_sb_str(&sb, cy_str_z(e->loc->file)); cy_sb_lit(&sb, ":", 1); cy_sb_i64(&sb, e->loc->line); cy_sb_lit(&sb, ": ", 2); }
  cy_describe_exc(e, &sb); cy_sb_lit(&sb, "\n", 1);
  cy_out(sb.p, sb.len);
  return false;
}
static void bg_test_report(i64 total, i64 failed) {
  CySB sb; cy_sb_init(&sb);
  cy_sb_i64(&sb, total - failed); cy_sb_lit(&sb, " passed, ", 9); cy_sb_i64(&sb, failed); cy_sb_lit(&sb, " failed\n", 8);
  cy_out(sb.p, sb.len);
  if (failed) cy_exit(1);
}
