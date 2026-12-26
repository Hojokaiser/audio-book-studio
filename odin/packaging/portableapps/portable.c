/* AudioBookStudioPortable.exe: starts the program in App and has it keep everything in Data, next to it.
   Nothing is written to the computer's own folders or the registry. */
#include <windows.h>
#include <wchar.h>

#define N 32768
static wchar_t root[N], exe[N], data[N], cmd[N * 2];

static int fail(const wchar_t *text)
{
    MessageBoxW(NULL, text, L"Audio Book Studio Portable", MB_ICONERROR);
    return 1;
}

/* What follows the program's own name on the command line, as it is. */
static const wchar_t *rest(const wchar_t *p)
{
    int quoted = 0;
    for (; *p && (quoted || (*p != L' ' && *p != L'\t')); p++)
        if (*p == L'"') quoted = !quoted;
    while (*p == L' ' || *p == L'\t') p++;
    return p;
}

int WINAPI wWinMain(HINSTANCE a, HINSTANCE b, LPWSTR c, int d)
{
    DWORD n = GetModuleFileNameW(NULL, root, N);
    wchar_t *end = n && n < N ? wcsrchr(root, L'\\') : NULL;
    if (!end) return fail(L"The folder of this program could not be found.");
    *end = 0;
    swprintf(exe, N, L"%ls\\App\\AudioBookStudio\\AudioBookStudio.exe", root);
    swprintf(data, N, L"%ls\\Data", root);
    if (GetFileAttributesW(exe) == INVALID_FILE_ATTRIBUTES)
        return fail(L"Some files are missing. Please install Audio Book Studio Portable again. Your settings in the Data folder are kept.");
    if (!CreateDirectoryW(data, NULL) && GetLastError() != ERROR_ALREADY_EXISTS)
        return fail(L"The Data folder cannot be written. Is the drive write-protected?");
    SetEnvironmentVariableW(L"ABS_DATA", data);
    swprintf(cmd, N * 2, L"\"%ls\" %ls", exe, rest(GetCommandLineW()));

    STARTUPINFOW s = {.cb = sizeof s};
    PROCESS_INFORMATION p;
    if (!CreateProcessW(exe, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &s, &p))
        return fail(L"Audio Book Studio could not be started.");
    AllowSetForegroundWindow(p.dwProcessId);
    CloseHandle(p.hThread);
    CloseHandle(p.hProcess);
    return 0;
}
