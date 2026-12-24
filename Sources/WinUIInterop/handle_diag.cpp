// Diagnosis only (ci-p2-launch-crash): which handles does the console code close?
// 僅供診斷(ci-p2-launch-crash):主控台那段程式關掉了哪些 handle?
//
// SCUI_DIAG_LOG   a directory; each process writes <pid>.txt there / 目錄；每個行程寫一份 <pid>.txt
// SCUI_DIAG_MODE  skip: no console code at all; once: only its first run; trace: the kernel records every handle
//                 open and close, and raises on a bad one
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string>
#include <map>
#include "WinUIInterop.h"

namespace {
typedef LONG(NTAPI *QueryObject)(HANDLE, int, void *, ULONG, ULONG *);
typedef LONG(NTAPI *SetProcess)(HANDLE, int, void *, ULONG);
struct Name { USHORT length, maximum; wchar_t *text; };

std::map<ULONG_PTR, std::string> before;

std::string query(QueryObject function, HANDLE handle, int kind) {
    alignas(8) char buffer[2048];
    ULONG size = 0;
    if (function(handle, kind, buffer, sizeof(buffer), &size) < 0) return "";
    Name *name = reinterpret_cast<Name *>(buffer);
    if (!name->text) return "(no name)";
    char text[1024];
    int count = WideCharToMultiByte(CP_UTF8, 0, name->text, name->length / 2, text, sizeof(text), nullptr, nullptr);
    return std::string(text, count);
}

std::string describe(QueryObject function, HANDLE handle) {
    std::string type = query(function, handle, 2);
    // Only these names are safe to ask for: a pipe's can block. / 只有這些名稱可以安全查詢:pipe 的名稱可能卡住。
    if (type == "Key" || type == "Event" || type == "Section" || type == "Directory") {
        type += " " + query(function, handle, 1);
    } else if (type == "File") {
        type += " filetype=" + std::to_string(GetFileType(handle));
    }
    return type;
}
}  // namespace

extern "C" int scui_diag_mode(const char *name) {
    char value[32] = "";
    GetEnvironmentVariableA("SCUI_DIAG_MODE", value, sizeof(value));
    return strcmp(value, name) == 0;
}

extern "C" void scui_diag_trace_handles(void) {
    auto set = reinterpret_cast<SetProcess>(
        GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtSetInformationProcess"));
    struct { ULONG flags; ULONG slots; } request = {0, 0x10000};
    if (set) set(GetCurrentProcess(), 32, &request, sizeof(request));
}

extern "C" void scui_diag_handles(const char *label, long long in, long long out, long long err) {
    char directory[MAX_PATH] = "";
    if (!GetEnvironmentVariableA("SCUI_DIAG_LOG", directory, sizeof(directory))) return;
    auto function = reinterpret_cast<QueryObject>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQueryObject"));
    if (!function) return;
    std::map<ULONG_PTR, std::string> now;
    for (ULONG_PTR value = 4; value < 0x1800; value += 4) {
        HANDLE handle = reinterpret_cast<HANDLE>(value);
        DWORD flags = 0;
        if (GetHandleInformation(handle, &flags)) now[value] = describe(function, handle);
    }
    std::string text = std::string("== ") + label;
    char line[256];
    snprintf(line, sizeof(line), " t%lu crt=%llx,%llx,%llx std=%llx,%llx,%llx open=%zu\n", GetCurrentThreadId(),
             in, out, err, (long long)GetStdHandle(STD_INPUT_HANDLE), (long long)GetStdHandle(STD_OUTPUT_HANDLE),
             (long long)GetStdHandle(STD_ERROR_HANDLE), now.size());
    text += line;
    for (auto &entry : before) {
        auto found = now.find(entry.first);
        if (found != now.end() && found->second == entry.second) continue;
        snprintf(line, sizeof(line), "  %llx: ", (long long)entry.first);
        text += line + entry.second + " -> " + (found == now.end() ? "CLOSED" : found->second) + "\n";
    }
    for (long long value : {in, out, err}) {
        auto found = now.find((ULONG_PTR)value);
        snprintf(line, sizeof(line), "  stream %llx is ", value);
        text += line + (found == now.end() ? std::string("not open") : found->second) + "\n";
    }
    before = now;
    // Opened and closed here, after the listing, so it is never in one. / 在列舉之後才開關，所以不會出現在清單裡。
    std::string path = std::string(directory) + "\\" + std::to_string(GetCurrentProcessId()) + ".txt";
    HANDLE file = CreateFileA(path.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ, nullptr, OPEN_ALWAYS, 0, nullptr);
    if (file == INVALID_HANDLE_VALUE) return;
    DWORD written = 0;
    WriteFile(file, text.data(), (DWORD)text.size(), &written, nullptr);
    CloseHandle(file);
}
