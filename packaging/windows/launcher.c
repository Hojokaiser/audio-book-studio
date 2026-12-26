/* AudioBookStudio.exe: starts the Python and GTK that lie next to it, in this very process,
   so Windows shows the right name and icon. */
#include <windows.h>
#include <stdlib.h>
#include <wchar.h>

#define N 32768
static wchar_t root[N], buf[N * 2];

static void put(const wchar_t *name, const wchar_t *below)
{
    swprintf(buf, N * 2, L"%ls\\%ls", root, below);
    _wputenv_s(name, buf);              /* also changes what child processes get */
}

int WINAPI wWinMain(HINSTANCE a, HINSTANCE b, LPWSTR c, int d)
{
    GetModuleFileNameW(NULL, root, N);
    *wcsrchr(root, L'\\') = 0;
    const wchar_t *old = _wgetenv(L"PATH");
    swprintf(buf, N * 2, L"%ls\\bin;%ls", root, old ? old : L"");
    _wputenv_s(L"PATH", buf);
    _wputenv_s(L"PYTHONHOME", root);
    _wputenv_s(L"PYTHONPATH", L"");
    _wputenv_s(L"PYTHONDONTWRITEBYTECODE", L"1");
    _wputenv_s(L"PYTHONUTF8", L"1");
    put(L"GI_TYPELIB_PATH", L"lib\\girepository-1.0");
    put(L"GST_PLUGIN_SYSTEM_PATH_1_0", L"lib\\gstreamer-1.0");
    _wputenv_s(L"GST_PLUGIN_PATH_1_0", L"");
    _wputenv_s(L"GST_REGISTRY_FORK", L"no");
    put(L"GSETTINGS_SCHEMA_DIR", L"share\\glib-2.0\\schemas");
    put(L"XDG_DATA_DIRS", L"share");

    swprintf(buf, N * 2, L"%ls\\bin", root);
    SetDllDirectoryW(buf);
    swprintf(buf, N * 2, L"%ls\\bin\\" PYDLL, root);
    HMODULE py = LoadLibraryExW(buf, NULL, LOAD_WITH_ALTERED_SEARCH_PATH);
    int (*run)(int, wchar_t **) = py ? (int (*)(int, wchar_t **))(void *)GetProcAddress(py, "Py_Main") : NULL;
    if (!run) {
        MessageBoxW(NULL, L"Some files are missing. Unpack the whole zip file into one folder and start AudioBookStudio.exe there.",
                    L"Audio Book Studio", MB_ICONERROR);
        return 1;
    }
    wchar_t **args = calloc(__argc + 2, sizeof *args);
    static wchar_t script[N];
    swprintf(script, N, L"%ls\\app\\start.py", root);
    args[0] = __wargv[0];
    args[1] = script;
    for (int i = 1; i < __argc; i++) args[i + 1] = __wargv[i];
    return run(__argc + 1, args);
}
