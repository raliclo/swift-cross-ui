// Makes a root-enumerated device and installs a driver for it, as `devcon install INF ID` does; devcon is not
// on the runner. / 建立 root 列舉的裝置並為它安裝 driver,與 `devcon install INF ID` 相同;runner 上沒有 devcon。
//   p151_add_device.exe C:\full\path\to\driver.inf hardware\id
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <cfgmgr32.h>
#include <newdev.h>
#include <setupapi.h>
#include <stdio.h>

static int failed(const char *call) {
    printf("%s: error 0x%08lX\n", call, GetLastError());
    return 1;
}

int wmain(int count, wchar_t **arguments) {
    if (count != 3) {
        return 64;
    }
    wchar_t id[256] = {0}, name[MAX_CLASS_NAME_LEN];
    GUID class;
    BOOL reboot = FALSE;
    SP_DEVINFO_DATA device = {sizeof device};
    wcsncpy_s(id, 254, arguments[2], _TRUNCATE); // two zeros end the list / 以兩個零結束清單
    if (!SetupDiGetINFClassW(arguments[1], &class, name, MAX_CLASS_NAME_LEN, NULL)) {
        return failed("SetupDiGetINFClass");
    }
    HDEVINFO list = SetupDiCreateDeviceInfoList(&class, NULL);
    if (list == INVALID_HANDLE_VALUE) {
        return failed("SetupDiCreateDeviceInfoList");
    }
    if (!SetupDiCreateDeviceInfoW(list, name, &class, NULL, NULL, DICD_GENERATE_ID, &device)) {
        return failed("SetupDiCreateDeviceInfo");
    }
    if (!SetupDiSetDeviceRegistryPropertyW(list, &device, SPDRP_HARDWAREID, (const BYTE *)id,
                                           (DWORD)((wcslen(id) + 2) * sizeof(wchar_t)))) {
        return failed("SetupDiSetDeviceRegistryProperty");
    }
    if (!SetupDiCallClassInstaller(DIF_REGISTERDEVICE, list, &device)) {
        return failed("DIF_REGISTERDEVICE");
    }
    if (!UpdateDriverForPlugAndPlayDevicesW(NULL, arguments[2], arguments[1], INSTALLFLAG_FORCE,
                                            &reboot)) {
        return failed("UpdateDriverForPlugAndPlayDevices");
    }
    printf("installed, reboot %d\n", reboot);
    return 0;
}
