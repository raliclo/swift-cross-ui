// console_probe: runs a Windows GUI app in one console situation and reports what
// reached the console and what the app said through OutputDebugString.
//
//   console_probe.exe console SECONDS -- APP [ARGS...]   a hidden console of our own;
//                                                         the app attaches to it
//   console_probe.exe none SECONDS -- APP [ARGS...]      no console at all
//   console_probe.exe file SECONDS OUT -- APP [ARGS...]  stdout and stderr to OUT
//
// Prints "console: " before each non-empty line left in the console buffer, and
// "debug: " before each OutputDebugString line from the app's process, then
// "exit: " with the app's exit code (or "killed" after SECONDS). Written for
// WinUIBackend's Console.swift (attachToParentConsole), whose paths could not be
// seen any other way: a console's text and debug strings never reach a pipe.
//
// Built with: clang++ -O2 -std=c++17 testapp/console_probe.cpp -o testapp/helper/bin/console_probe.exe -luser32
//
// console_probe:讓 Windows GUI app 在某一種主控台情況下執行，回報實際寫到主控台的內容，以及 app 經由
// OutputDebugString 說的話。console:我們自己的隱藏主控台,app 附加到它；none:完全沒有主控台;file:stdout 與
// stderr 導向 OUT。為 WinUIBackend 的 Console.swift(attachToParentConsole)而寫：主控台上的文字與除錯字串
// 都不會出現在管線裡，沒有其他方法看得到這些路徑。

#include <windows.h>

#include <atomic>
#include <cstdio>
#include <string>
#include <thread>
#include <vector>

namespace {

std::atomic<DWORD> childId{0};
std::atomic<bool> listening{true};

// The DBWIN protocol a debugger viewer uses: one listener per session at a time.
// DBWIN 協定，也就是除錯訊息檢視器用的方式；同一個工作階段一次只能有一個接收者。
void listenForDebugStrings() {
    HANDLE ready = CreateEventW(nullptr, FALSE, FALSE, L"DBWIN_BUFFER_READY");
    HANDLE data = CreateEventW(nullptr, FALSE, FALSE, L"DBWIN_DATA_READY");
    HANDLE mapping = CreateFileMappingW(INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE, 0, 4096, L"DBWIN_BUFFER");
    if (!ready || !data || !mapping) {
        std::printf("debug-listener: unavailable (error %lu)\n", GetLastError());
        return;
    }
    auto* view = static_cast<char*>(MapViewOfFile(mapping, FILE_MAP_READ, 0, 0, 4096));
    if (!view) return;
    while (listening) {
        SetEvent(ready);
        if (WaitForSingleObject(data, 200) != WAIT_OBJECT_0) continue;
        DWORD pid = *reinterpret_cast<DWORD*>(view);
        if (pid == childId) {
            std::string text(view + sizeof(DWORD));
            while (!text.empty() && (text.back() == '\n' || text.back() == '\r')) text.pop_back();
            std::printf("debug: %s\n", text.c_str());
            std::fflush(stdout);
        }
    }
}

std::wstring quoted(const wchar_t* argument) {
    std::wstring result = L"\"";
    result += argument;
    result += L"\"";
    return result;
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
    if (argc < 5 || std::wstring(argv[1]) == L"--help") {
        std::printf("usage: console_probe console|none SECONDS -- APP [ARGS...]\n"
                    "       console_probe file SECONDS OUT -- APP [ARGS...]\n");
        return 2;
    }
    std::wstring mode = argv[1];
    DWORD seconds = static_cast<DWORD>(_wtoi(argv[2]));
    int next = 3;
    HANDLE outFile = INVALID_HANDLE_VALUE;
    if (mode == L"file") {
        SECURITY_ATTRIBUTES inherit{sizeof(inherit), nullptr, TRUE};
        outFile = CreateFileW(argv[next++], GENERIC_WRITE, FILE_SHARE_READ, &inherit, CREATE_ALWAYS, 0, nullptr);
        if (outFile == INVALID_HANDLE_VALUE) {
            std::printf("cannot create the output file\n");
            return 2;
        }
    }
    if (next >= argc || std::wstring(argv[next]) != L"--") {
        std::printf("expected -- before the app\n");
        return 2;
    }
    ++next;
    std::wstring command;
    for (int i = next; i < argc; ++i) {
        if (!command.empty()) command += L" ";
        command += quoted(argv[i]);
    }

    // Our own report goes to a duplicate of stdout taken before any console change.
    // 我們自己的報告寫到在改動主控台之前就複製好的 stdout。
    HANDLE console = nullptr;
    if (mode == L"console") {
        FreeConsole();
        if (!AllocConsole()) {
            std::printf("AllocConsole failed (error %lu)\n", GetLastError());
            return 2;
        }
        ShowWindow(GetConsoleWindow(), SW_HIDE);
        console = CreateFileW(L"CONOUT$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                              nullptr, OPEN_EXISTING, 0, nullptr);
    } else if (mode == L"none") {
        FreeConsole();
    }

    std::thread listener(listenForDebugStrings);
    Sleep(100);

    STARTUPINFOW startup{sizeof(startup)};
    BOOL inherit = FALSE;
    DWORD flags = 0;
    if (mode == L"file") {
        startup.dwFlags = STARTF_USESTDHANDLES;
        startup.hStdInput = nullptr;
        startup.hStdOutput = outFile;
        startup.hStdError = outFile;
        inherit = TRUE;
    } else if (mode == L"console") {
        // The console's own handles, not ours: ours are the caller's pipe, and an app
        // handed a pipe treats it as a redirect and never attaches (seen 2026-12-08).
        // 給主控台自己的 handle,不是我們的：我們的是呼叫端的管線,app 拿到管線會當成重導而不附加(2026-12-08 實測)。
        SECURITY_ATTRIBUTES inheritable{sizeof(inheritable), nullptr, TRUE};
        startup.dwFlags = STARTF_USESTDHANDLES;
        startup.hStdInput = CreateFileW(L"CONIN$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                        &inheritable, OPEN_EXISTING, 0, nullptr);
        startup.hStdOutput = CreateFileW(L"CONOUT$", GENERIC_READ | GENERIC_WRITE,
                                         FILE_SHARE_READ | FILE_SHARE_WRITE, &inheritable, OPEN_EXISTING, 0, nullptr);
        startup.hStdError = startup.hStdOutput;
        inherit = TRUE;
    } else if (mode == L"none") {
        // No handles at all, as for an app started with nothing attached.
        // 完全沒有 handle,如同什麼都沒接上就被啟動的 app。
        startup.dwFlags = STARTF_USESTDHANDLES;
        flags = DETACHED_PROCESS;
    }
    PROCESS_INFORMATION process{};
    if (!CreateProcessW(nullptr, command.data(), nullptr, nullptr, inherit, flags, nullptr, nullptr, &startup,
                        &process)) {
        std::printf("CreateProcess failed (error %lu)\n", GetLastError());
        listening = false;
        listener.join();
        return 2;
    }
    childId = process.dwProcessId;
    std::string ending;
    if (WaitForSingleObject(process.hProcess, seconds * 1000) == WAIT_TIMEOUT) {
        TerminateProcess(process.hProcess, 1);
        WaitForSingleObject(process.hProcess, 5000);
        ending = "killed after " + std::to_string(seconds) + " s";
    } else {
        DWORD code = 0;
        GetExitCodeProcess(process.hProcess, &code);
        char buffer[32];
        std::snprintf(buffer, sizeof buffer, "0x%08lX", code);
        ending = buffer;
    }
    Sleep(300);
    listening = false;
    listener.join();

    if (console && console != INVALID_HANDLE_VALUE) {
        CONSOLE_SCREEN_BUFFER_INFO info{};
        GetConsoleScreenBufferInfo(console, &info);
        int lines = 0;
        for (SHORT row = 0; row < info.dwSize.Y; ++row) {
            std::vector<wchar_t> cells(info.dwSize.X);
            DWORD read = 0;
            ReadConsoleOutputCharacterW(console, cells.data(), info.dwSize.X, COORD{0, row}, &read);
            std::wstring line(cells.data(), read);
            while (!line.empty() && line.back() == L' ') line.pop_back();
            if (line.empty()) continue;
            int size = WideCharToMultiByte(CP_UTF8, 0, line.c_str(), -1, nullptr, 0, nullptr, nullptr);
            std::string utf8(size, '\0');
            WideCharToMultiByte(CP_UTF8, 0, line.c_str(), -1, utf8.data(), size, nullptr, nullptr);
            utf8.pop_back();
            std::printf("console: %s\n", utf8.c_str());
            ++lines;
        }
        std::printf("console lines: %d\n", lines);
    }
    std::printf("exit: %s\n", ending.c_str());
    return 0;
}
