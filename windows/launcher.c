/* Minimal x64 GUI launcher for the private CPython runtime. No shell or PATH lookup. */
typedef unsigned short WCHAR;
typedef unsigned long DWORD;
typedef void *HANDLE;
__declspec(dllimport) DWORD GetModuleFileNameW(HANDLE, WCHAR *, DWORD);
__declspec(dllimport) HANDLE LoadLibraryExW(const WCHAR *, HANDLE, DWORD);
__declspec(dllimport) void *GetProcAddress(HANDLE, const char *);
__declspec(dllimport) void ExitProcess(DWORD);
__declspec(dllimport) int MessageBoxW(HANDLE, const WCHAR *, const WCHAR *, DWORD);
typedef int (*Entry)(int, WCHAR **);

static WCHAR path[32768];
void start(void) {
    DWORD n = GetModuleFileNameW(0, path, 32768);
    if (n && n < 32730) {
        while (n && path[n-1] != '\\') --n;
        const WCHAR *suffix = L"runtime\\python313.dll";
        for (DWORD i=0; suffix[i]; ++i) path[n+i] = suffix[i];
        HANDLE python = LoadLibraryExW(path, 0, 0x00000900);
        const WCHAR *abi = L"runtime\\python3.dll";
        DWORD j=0;
        for (; abi[j]; ++j) path[n+j]=abi[j];
        path[n+j]=0;
        if (python && !LoadLibraryExW(path, 0, 0x00000900)) python=0;
        Entry mainPy = python ? (Entry)GetProcAddress(python, "Py_Main") : 0;
        if (mainPy) {
            WCHAR *args[] = {L"LumenTex", L"-B", L"-m", L"lumentex", 0};
            if (!mainPy(4,args)) ExitProcess(0);
        }
    }
    MessageBoxW(0, L"Launch failed. Extract the complete ZIP, including the runtime folder.", L"LumenTex", 16);
    ExitProcess(1);
}
