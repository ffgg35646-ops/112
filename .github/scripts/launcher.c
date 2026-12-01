#define UNICODE
#define _UNICODE
#include <windows.h>
#include <shellapi.h>
#include <wchar.h>

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR commandLine, int show) {
    wchar_t self[MAX_PATH];
    wchar_t base[MAX_PATH];
    wchar_t programDir[MAX_PATH];
    wchar_t batch[MAX_PATH];
    wchar_t systemDir[MAX_PATH];
    wchar_t marker[MAX_PATH];
    wchar_t cmdExe[MAX_PATH];
    wchar_t parameters[MAX_PATH * 2];

    DWORD n = GetModuleFileNameW(NULL, self, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) {
        MessageBoxW(NULL, L"تعذر تحديد مكان تشغيل البرنامج.", L"برنامج الميزان", MB_OK | MB_ICONERROR);
        return 1;
    }
    wcscpy(base, self);
    wchar_t *slash = wcsrchr(base, L'\\');
    if (!slash) {
        MessageBoxW(NULL, L"مسار تشغيل البرنامج غير صحيح.", L"برنامج الميزان", MB_OK | MB_ICONERROR);
        return 1;
    }
    *slash = L'\0';

    if (swprintf(programDir, MAX_PATH, L"%ls\\ملفات البرنامج", base) < 0 ||
        swprintf(batch, MAX_PATH, L"%ls\\تشغيل_الميزان.bat", programDir) < 0) {
        MessageBoxW(NULL, L"مسار ملفات البرنامج طويل جدًا.", L"برنامج الميزان", MB_OK | MB_ICONERROR);
        return 1;
    }
    if (GetFileAttributesW(batch) == INVALID_FILE_ATTRIBUTES) {
        MessageBoxW(NULL, L"لم يتم العثور على ملفات البرنامج. تأكد من فك ضغط المجلد بالكامل.", L"برنامج الميزان", MB_OK | MB_ICONERROR);
        return 1;
    }

    /* A 32-bit launcher receives the matching 32-bit system directory:
       SysWOW64 on 64-bit Windows, System32 on 32-bit Windows. */
    n = GetSystemDirectoryW(systemDir, MAX_PATH);
    if (n == 0 || n >= MAX_PATH ||
        swprintf(marker, MAX_PATH, L"%ls\\WeightScalePortableRuntime_339FIX1_20261201.ok", systemDir) < 0 ||
        swprintf(cmdExe, MAX_PATH, L"%ls\\cmd.exe", systemDir) < 0) {
        MessageBoxW(NULL, L"تعذر تحديد مجلد مكونات ويندوز.", L"برنامج الميزان", MB_OK | MB_ICONERROR);
        return 1;
    }

    if (GetFileAttributesW(marker) == INVALID_FILE_ATTRIBUTES) {
        /* Elevate only the first-time component setup, not every normal launch. */
        if (swprintf(parameters, MAX_PATH * 2, L"/c call \"%ls\" /install", batch) < 0) {
            MessageBoxW(NULL, L"مسار تشغيل البرنامج طويل جدًا.", L"برنامج الميزان", MB_OK | MB_ICONERROR);
            return 1;
        }
        HINSTANCE elevated = ShellExecuteW(NULL, L"runas", cmdExe, parameters, programDir, SW_SHOWNORMAL);
        if ((INT_PTR)elevated <= 32) {
            MessageBoxW(NULL, L"يجب الموافقة على رسالة مسؤول النظام لتثبيت مكونات الميزان لأول مرة.", L"برنامج الميزان", MB_OK | MB_ICONERROR);
            return 1;
        }
        return 0;
    }

    HINSTANCE result = ShellExecuteW(NULL, L"open", batch, NULL, programDir, SW_SHOWNORMAL);
    if ((INT_PTR)result <= 32) {
        MessageBoxW(NULL, L"تعذر تشغيل برنامج الميزان. تأكد من وجود ملفات البرنامج بجوار أيقونة التشغيل.", L"برنامج الميزان", MB_OK | MB_ICONERROR);
        return 1;
    }
    return 0;
}
