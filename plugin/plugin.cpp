// What the window's script cannot do by itself.
//
// The mouse: while the window is open the runner's own "cursor unlocked" state (F6) is on, so
// the system arrow is shown and the camera does not take the mouse; the state from before comes
// back on closing. Scripts cannot read the cursor or the wheel, so both are sent to them. With
// an unknown runner build the state is left alone and the script draws its own arrow.
//
// The gun pictures: game_icons.hpp. The script asks for them and gets their place in memory.
//
// The fonts: the runner loads them only from a file, so they are put next to the script.
#include "game_icons.hpp"
#include "unlock_flag.hpp"
#include "wheel_hook.hpp"
#include <vise.hpp>
#include <atomic>
#include <cstdio>
#include <exception>
#include <string>
#include <string_view>
#include <thread>
#include <utility>

namespace {
// Script tick thread only.
volatile char* g_flag = nullptr;
bool g_open = false;
char g_before = 0;
WheelHook g_wheel;

GameIcons g_icons; // belongs to the thread until g_ready
std::thread g_loader;
std::atomic<bool> g_ready{false};
bool g_asked = false;

HWND game_window()
{
    const HWND window = GetForegroundWindow();
    DWORD pid = 0;
    GetWindowThreadProcessId(window, &pid);
    return pid == GetCurrentProcessId() ? window : nullptr;
}

// The runner shows or hides the arrow on WM_SETCURSOR; do not wait for the mouse to move.
void refresh_arrow()
{
    if (const HWND window = game_window())
        PostMessageW(window, WM_SETCURSOR, reinterpret_cast<WPARAM>(window), HTCLIENT);
}

void VISE_CALL on_open(void*, vise_str_view_t, vise_str_view_t payload)
{
    const bool open = std::string_view(payload.data, payload.len) == "true";
    if (open == g_open)
        return;
    g_open = open;
    if (!open)
        g_wheel.detach();
    if (!g_flag)
        return;
    if (open)
        g_before = InterlockedExchange8(g_flag, 1);
    else
        InterlockedExchange8(g_flag, g_before);
    refresh_arrow();
}

void VISE_CALL on_ask(void*, vise_str_view_t, vise_str_view_t)
{
    g_asked = true;
    if (!g_loader.joinable())
        g_loader = std::thread([] {
            try {
                g_icons.load(find_ui_store());
            } catch (const std::exception& e) {
                g_icons.entries.clear();
                g_icons.error = e.what();
            }
            g_ready = true;
        });
}

// Addresses, then item, x, y, w, h in the atlas, full w, h and its first pixel for each picture.
void send_icons(vise::Host& api)
{
    if (!g_icons.error.empty())
        api.log(VISE_LOG_WARN, ("[gun-locker] no gun pictures: " + g_icons.error).c_str());
    char part[128];
    std::snprintf(part, sizeof part, "{\"atlas\":\"%p\",\"full\":\"%p\",\"icons\":[",
                  static_cast<const void*>(g_icons.atlas.data()), static_cast<const void*>(g_icons.full.data()));
    std::string json = part;
    for (const auto& e : g_icons.entries) {
        std::snprintf(part, sizeof part, "%s[%u,%u,%u,%u,%u,%u,%u,%u]", &e == g_icons.entries.data() ? "" : ",", e.item,
                      e.x, e.y, e.w, e.h, e.full_w, e.full_h, e.full_at);
        json += part;
    }
    api.emit_event("gun_locker.icons", json + "]}");
}

// text.ttf and bold.ttf from the plugin's resources, if the script's folder has no such file.
void put_fonts()
{
    HMODULE self = nullptr;
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCWSTR>(&put_fonts), &self);
    wchar_t path[4096]{};
    const DWORD n = GetModuleFileNameW(self, path, 4096);
    if (!n || n >= 4096)
        return;
    std::wstring folder = path; // ...\plugins\gun-locker.asi
    folder.resize(folder.find_last_of(L'\\'));
    folder.resize(folder.find_last_of(L'\\') + 1);
    folder += L"scripts\\gun_locker";
    CreateDirectoryW(folder.c_str(), nullptr);
    for (const auto& [id, name] : {std::pair{101, L"\\text.ttf"}, std::pair{102, L"\\bold.ttf"}}) {
        const HRSRC found = FindResourceW(self, MAKEINTRESOURCEW(id), MAKEINTRESOURCEW(10)); // 10: RCDATA
        const HGLOBAL loaded = found ? LoadResource(self, found) : nullptr;
        const HANDLE file = loaded ? CreateFileW((folder + name).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, 0, nullptr)
                                   : INVALID_HANDLE_VALUE;
        if (file == INVALID_HANDLE_VALUE)
            continue;
        DWORD written = 0;
        WriteFile(file, LockResource(loaded), SizeofResource(self, found), &written, nullptr);
        CloseHandle(file);
    }
}

void VISE_CALL on_tick(void* user, double)
{
    vise::Host api(static_cast<const vise_host_api_v1*>(user));
    if (g_asked && g_ready) {
        g_asked = false;
        send_icons(api);
    }
    if (!g_open)
        return;
    if (g_flag && InterlockedExchange8(g_flag, 1) == 0) // F6 pressed in the window
        refresh_arrow();
    const HWND window = game_window();
    g_wheel.attach(window);
    POINT p{};
    RECT r{};
    if (!window || !GetCursorPos(&p) || !ScreenToClient(window, &p) || !GetClientRect(window, &r) || r.right <= 0 ||
        r.bottom <= 0)
        return;
    char json[160];
    std::snprintf(json, sizeof json, "{\"x\":%ld,\"y\":%ld,\"w\":%ld,\"h\":%ld,\"arrow\":%s,\"wheel\":%d}", p.x, p.y, r.right,
                  r.bottom, g_flag ? "true" : "false", g_wheel.take());
    api.emit_event("gun_locker.cursor", json);
}
} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    vise::Host api(host);
    if (const auto s = api.check(); s != VISE_OK)
        return s;
    if (const auto s = vise::fill_info(info, "gun-locker", "1.0.0", "shuwarida"); s != VISE_OK)
        return s;
    g_flag = find_unlock_flag(reinterpret_cast<uint8_t*>(GetModuleHandleW(nullptr)));
    vise_handle_t handle{};
    if (const auto s = api.subscribe_event("gun_locker.open", &on_open, nullptr, &handle); s != VISE_OK)
        return s;
    if (const auto s = api.subscribe_event("gun_locker.ask_icons", &on_ask, nullptr, &handle); s != VISE_OK)
        return s;
    put_fonts();
    api.log(VISE_LOG_INFO, g_flag ? "[gun-locker] loaded, system arrow" : "[gun-locker] loaded, unlock state not found: drawn arrow");
    return api.register_tick(&on_tick, const_cast<vise_host_api_v1*>(host), &handle);
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1*)
{
    g_wheel.detach();
    if (g_loader.joinable())
        g_loader.join();
}
