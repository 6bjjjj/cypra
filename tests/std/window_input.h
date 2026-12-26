/* For test_pygame.cyp: messages of Windows to the program's own hidden window, as if a user were there. Nothing real is moved or pressed. */
#include "cypra.h"
#ifdef _WIN32
#include <windows.h>
static void ti_post(i64 msg, i64 a, i64 b) {
  DWORD owner = 0;
  for (HWND w = NULL; (w = FindWindowExW(NULL, w, L"CypraWindow", NULL));) {
    GetWindowThreadProcessId(w, &owner);
    if (owner == GetCurrentProcessId()) { PostMessageW(w, (UINT)msg, (WPARAM)a, (LPARAM)b); return; }
  }
}
#else
static void ti_post(i64 msg, i64 a, i64 b) {}
#endif
