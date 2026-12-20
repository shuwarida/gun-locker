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
#include "vicehook.hpp"
#include "wheel_hook.hpp"
#include <vise.hpp>
#include <atomic>
#include <cstdio>
#include <exception>
#include <memory>
#include <string>
#include <string_view>
#include <thread>
#include <utility>

namespace {
constexpr auto NEEDED_MINOR = 8;

// Script tick thread only.
volatile char* g_flag = nullptr;
bool g_open = false;
char g_before = 0;
WheelHook g_wheel;
std::unique_ptr<ViceHook> g_vicehook; // null under VISE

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
    if (!g_ready && !g_loader.joinable())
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

void VISE_CALL on_draw(void*, vise_str_view_t, vise_str_view_t payload)
{
    g_vicehook->receive({payload.data, payload.len});
}

// ViceHook's script host asks the window's size once, maybe before there is a window.
void send_screen(vise::Host& api)
{
    static ULONGLONG next = 0;
    RECT r{};
    const HWND window = game_window();
    if (GetTickCount64() < next || !window || !GetClientRect(window, &r) || r.right <= 0 || r.bottom <= 0)
        return;
    next = GetTickCount64() + 500;
    char json[64];
    std::snprintf(json, sizeof json, "{\"w\":%ld,\"h\":%ld}", r.right, r.bottom);
    api.emit_event("gun_locker.screen", json);
}

// Only addresses: the list itself is longer than the runner lets an event be.
void send_icons(vise::Host& api)
{
    if (!g_icons.error.empty())
        api.log(VISE_LOG_WARN, ("[gun-locker] no gun pictures: " + g_icons.error).c_str());
    char json[160];
    std::snprintf(json, sizeof json, "{\"atlas\":\"%p\",\"full\":\"%p\",\"entries\":\"%p\",\"count\":%zu}",
                  static_cast<const void*>(g_icons.atlas.data()), static_cast<const void*>(g_icons.full.data()),
                  static_cast<const void*>(g_icons.entries.data()), g_icons.entries.size());
    api.emit_event("gun_locker.icons", json);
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
    if (g_vicehook) // mods\gun-locker.asi, next to the scripts folder
        folder = g_vicehook->folder();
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
        if (g_loader.joinable())
            g_loader.join(); // it is done; left as it is, it would end the game with an error on exit
        send_icons(api);
    }
    if (g_vicehook) {
        send_screen(api);
        g_vicehook->draw();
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
    std::snprintf(json, sizeof json, "{\"x\":%ld,\"y\":%ld,\"w\":%ld,\"h\":%ld,\"arrow\":%s,\"wheel\":%d,\"buttons\":%u}", p.x, p.y, r.right,
                  r.bottom, g_flag ? "true" : "false", g_wheel.take(), g_vicehook ? g_vicehook->buttons() : 0u);
    api.emit_event("gun_locker.cursor", json);
}
} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info)
{
    vise::Host api(host);
    // Not api.check(): it wants a host as new as the SDK. This plugin needs ticks, events and the
    // log only; ViceHook, for one, offers version 1.8.
    if (!host || host->abi_major != VISE_ABI_MAJOR || host->abi_minor < NEEDED_MINOR)
        return VISE_ERR_ABI_MISMATCH;
    if (const auto s = vise::fill_info(info, "gun-locker", "1.0.0", "shuwarida"); s != VISE_OK)
        return s;
    info->abi_minor = NEEDED_MINOR;
    g_flag = find_unlock_flag(reinterpret_cast<uint8_t*>(GetModuleHandleW(nullptr)));
    vise_handle_t handle{};
    if (const auto s = api.subscribe_event("gun_locker.open", &on_open, nullptr, &handle); s != VISE_OK)
        return s;
    if (const auto s = api.subscribe_event("gun_locker.ask_icons", &on_ask, nullptr, &handle); s != VISE_OK)
        return s;
    if (auto found = std::make_unique<ViceHook>(); *found) {
        if (!found->complete()) {
            api.log(VISE_LOG_WARN, "[gun-locker] this ViceHook is too old: 0.18.1 or newer is needed");
            return VISE_ERR_NOT_SUPPORTED;
        }
        g_vicehook = std::move(found);
        if (const auto s = api.subscribe_event("gun_locker.draw", &on_draw, nullptr, &handle); s != VISE_OK)
            return s;
    }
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
