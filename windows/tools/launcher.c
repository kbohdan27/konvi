/* Konvi.exe — запускає bin\convert.ps1 без чорного вікна.
   Без стандартної бібліотеки C: лише функції Windows, що є навіть у Windows XP/7. */
typedef unsigned short WCHAR;
typedef unsigned long DWORD;
typedef int BOOL;
typedef void *HANDLE;

typedef struct {
  DWORD cb; WCHAR *lpReserved; WCHAR *lpDesktop; WCHAR *lpTitle;
  DWORD dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
  unsigned short wShowWindow, cbReserved2; unsigned char *lpReserved2;
  HANDLE hStdInput, hStdOutput, hStdError;
} STARTUPINFOW;
typedef struct { HANDLE hProcess, hThread; DWORD dwProcessId, dwThreadId; } PROCESS_INFORMATION;

__declspec(dllimport) DWORD  __stdcall GetModuleFileNameW(HANDLE, WCHAR *, DWORD);
__declspec(dllimport) WCHAR *__stdcall GetCommandLineW(void);
__declspec(dllimport) DWORD  __stdcall GetEnvironmentVariableW(const WCHAR *, WCHAR *, DWORD);
__declspec(dllimport) DWORD  __stdcall GetFileAttributesW(const WCHAR *);
__declspec(dllimport) BOOL   __stdcall CreateProcessW(const WCHAR *, WCHAR *, void *, void *, BOOL, DWORD, void *, const WCHAR *, STARTUPINFOW *, PROCESS_INFORMATION *);
__declspec(dllimport) BOOL   __stdcall CloseHandle(HANDLE);
__declspec(dllimport) void   __stdcall ExitProcess(unsigned);
__declspec(dllimport) int    __stdcall MessageBoxW(HANDLE, const WCHAR *, const WCHAR *, unsigned);
__declspec(dllimport) DWORD  __stdcall WaitForSingleObject(HANDLE, DWORD);
__declspec(dllimport) BOOL   __stdcall GetExitCodeProcess(HANDLE, DWORD *);
__declspec(dllimport) HANDLE __stdcall CreateFileW(const WCHAR *, DWORD, DWORD, void *, DWORD, DWORD, HANDLE);
__declspec(dllimport) BOOL   __stdcall CreateDirectoryW(const WCHAR *, void *);
__declspec(dllimport) DWORD  __stdcall GetFileSize(HANDLE, DWORD *);
__declspec(dllimport) BOOL   __stdcall DeleteFileW(const WCHAR *);
typedef struct { DWORD nLength; void *lpSecurityDescriptor; BOOL bInheritHandle; } SECURITY_ATTRIBUTES;
#define INVALID ((HANDLE)(long)-1)

#define N 32768
static WCHAR dir[N], ps[N], script[N], cmd[N], root[512], logf[N], msg[N];
static SECURITY_ATTRIBUTES sa;
static STARTUPINFOW si;
static PROCESS_INFORMATION pi;

static int len(const WCHAR *s) { int n = 0; while (s[n]) n++; return n; }
static int app(WCHAR *d, int pos, const WCHAR *s) {
  while (*s && pos < N - 1) d[pos++] = *s++;
  d[pos] = 0; return pos;
}
static void fail(const WCHAR *msg) {
  MessageBoxW(0, msg, L"Konvi", 0x10);
  ExitProcess(1);
}

void start(void) {
  int i, p;
  /* папка, де лежить .exe */
  DWORD n = GetModuleFileNameW(0, dir, N);
  if (n == 0 || n >= N) fail(L"Cannot find program folder.");
  for (i = (int)n; i > 0 && dir[i - 1] != L'\\' && dir[i - 1] != L'/'; i--) ;
  dir[i] = 0;                                   /* dir закінчується на "\" */

  /* скрипт bin\convert.ps1 */
  p = app(script, 0, dir); app(script, p, L"bin\\convert.ps1");
  if (GetFileAttributesW(script) == 0xFFFFFFFF)
    fail(L"\u041d\u0435 \u0437\u043d\u0430\u0439\u0434\u0435\u043d\u043e \u043f\u0430\u043f\u043a\u0443 bin \u043f\u043e\u0440\u0443\u0447 \u0437 \u043f\u0440\u043e\u0433\u0440\u0430\u043c\u043e\u044e.\n\n\u0420\u043e\u0437\u043f\u0430\u043a\u0443\u0439\u0442\u0435 \u0430\u0440\u0445\u0456\u0432 \u043f\u043e\u0432\u043d\u0456\u0441\u0442\u044e \u0456 \u0437\u0430\u043f\u0443\u0441\u043a\u0430\u0439\u0442\u0435 \u043f\u0440\u043e\u0433\u0440\u0430\u043c\u0443 \u0437 \u0440\u043e\u0437\u043f\u0430\u043a\u043e\u0432\u0430\u043d\u043e\u0457 \u043f\u0430\u043f\u043a\u0438.");

  /* 64-бітний PowerShell (Sysnative), якщо є; інакше System32 */
  if (!GetEnvironmentVariableW(L"SystemRoot", root, 512)) app(root, 0, L"C:\\Windows");
  p = app(ps, 0, root); app(ps, p, L"\\Sysnative\\WindowsPowerShell\\v1.0\\powershell.exe");
  if (GetFileAttributesW(ps) == 0xFFFFFFFF) {
    p = app(ps, 0, root); app(ps, p, L"\\System32\\WindowsPowerShell\\v1.0\\powershell.exe");
  }
  if (GetFileAttributesW(ps) == 0xFFFFFFFF)
    fail(L"\u041d\u0430 \u0446\u044c\u043e\u043c\u0443 \u043a\u043e\u043c\u043f'\u044e\u0442\u0435\u0440\u0456 \u043d\u0435\u043c\u0430\u0454 Windows PowerShell.");

  /* командний рядок */
  p = app(cmd, 0, L"\"");
  p = app(cmd, p, ps);
  p = app(cmd, p, L"\" -NoProfile -ExecutionPolicy Bypass -STA -File \"");
  p = app(cmd, p, script);
  p = app(cmd, p, L"\"");

  /* передаємо далі файли, перетягнуті на .exe */
  {
    WCHAR *c = GetCommandLineW();
    if (*c == L'"') { c++; while (*c && *c != L'"') c++; if (*c) c++; }
    else { while (*c && *c != L' ' && *c != L'\t') c++; }
    p = app(cmd, p, c);
  }

  si.cb = sizeof(si);
  /* Помилки PowerShell до появи вікна пишемо у logs\\launcher-error.txt (поруч з програмою, а якщо не можна — у %APPDATA%) */
  {
    HANDLE hErr = INVALID, hNul;
    sa.nLength = sizeof(sa); sa.bInheritHandle = 1;
    p = app(logf, 0, dir); p = app(logf, p, L"logs");
    CreateDirectoryW(logf, 0);
    app(logf, p, L"\\launcher-error.txt");
    hErr = CreateFileW(logf, 0x40000000, 1, &sa, 2, 0x80, 0);          /* GENERIC_WRITE, CREATE_ALWAYS */
    if (hErr == INVALID) {
      WCHAR ad[512];
      if (GetEnvironmentVariableW(L"APPDATA", ad, 512)) {
        p = app(logf, 0, ad); p = app(logf, p, L"\\Konvi"); CreateDirectoryW(logf, 0);
        p = app(logf, p, L"\\logs"); CreateDirectoryW(logf, 0);
        app(logf, p, L"\\launcher-error.txt");
        hErr = CreateFileW(logf, 0x40000000, 1, &sa, 2, 0x80, 0);
      }
    }
    hNul = CreateFileW(L"NUL", 0x80000000, 3, &sa, 3, 0, 0);       /* GENERIC_READ, OPEN_EXISTING */
    if (hErr != INVALID && hNul != INVALID) {
      si.dwFlags = 0x100;                                               /* STARTF_USESTDHANDLES */
      si.hStdInput = hNul; si.hStdOutput = hErr; si.hStdError = hErr;
    } else { logf[0] = 0; }
    /* 0x08000000 = CREATE_NO_WINDOW: PowerShell без чорного вікна */
    if (!CreateProcessW(ps, cmd, 0, 0, si.dwFlags ? 1 : 0, 0x08000000, 0, dir, &si, &pi))
      fail(L"\u041d\u0435 \u0432\u0434\u0430\u043b\u043e\u0441\u044f \u0437\u0430\u043f\u0443\u0441\u0442\u0438\u0442\u0438 \u043a\u043e\u043d\u0432\u0435\u0440\u0442\u0435\u0440.");
    CloseHandle(pi.hThread);
    if (hNul != INVALID) CloseHandle(hNul);
    /* чекаємо, поки програма закриється: якщо PowerShell упав ще до вікна — кажемо про це зрозуміло */
    {
      DWORD code = 0, size = 0;
      WaitForSingleObject(pi.hProcess, 0xFFFFFFFF);
      GetExitCodeProcess(pi.hProcess, &code);
      CloseHandle(pi.hProcess);
      if (hErr != INVALID) { size = GetFileSize(hErr, 0); CloseHandle(hErr); }
      if (code != 0 && logf[0]) {
        p = app(msg, 0, L"\u041f\u0440\u043e\u0433\u0440\u0430\u043c\u0430 \u043d\u0435\u0441\u043f\u043e\u0434\u0456\u0432\u0430\u043d\u043e \u0437\u0430\u043a\u0440\u0438\u043b\u0430\u0441\u044f.\n\n\u041c\u043e\u0436\u043b\u0438\u0432\u043e, \u043d\u0430 \u0446\u044c\u043e\u043c\u0443 \u043a\u043e\u043c\u043f'\u044e\u0442\u0435\u0440\u0456 \u0437\u0430\u0431\u043e\u0440\u043e\u043d\u0435\u043d\u043e \u0437\u0430\u043f\u0443\u0441\u043a \u0441\u0446\u0435\u043d\u0430\u0440\u0456\u0457\u0432 PowerShell \u0430\u0431\u043e \u0431\u0440\u0430\u043a\u0443\u0454 \u043a\u043e\u043c\u043f\u043e\u043d\u0435\u043d\u0442\u0456\u0432 Windows.\n\n\u041f\u043e\u0434\u0440\u043e\u0431\u0438\u0446\u0456 \u0437\u0430\u043f\u0438\u0441\u0430\u043d\u043e \u0443 \u0444\u0430\u0439\u043b:\n");
        app(msg, p, logf);
        MessageBoxW(0, msg, L"Konvi", 0x30);
      } else if (logf[0] && size == 0) DeleteFileW(logf);
    }
  }
  ExitProcess(0);
}
