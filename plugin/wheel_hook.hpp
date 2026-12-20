// Counts the mouse wheel and keeps it from the game while the locker window is open, so
// scrolling the list does not switch weapons. WM_MOUSEWHEEL is a posted message: a hook on
// the window's own thread sees it before the window does and turns it into an empty one.
#pragma once
#include <windows.h>
#include <atomic>

class WheelHook {
public:
    // Call every tick while the window is open; does nothing once attached.
    void attach(HWND window)
    {
        if (hook_ || !window)
            return;
        turned_.store(0);
        hook_ = SetWindowsHookExW(WH_GETMESSAGE, &on_message, nullptr, GetWindowThreadProcessId(window, nullptr));
    }

    void detach()
    {
        if (hook_)
            UnhookWindowsHookEx(hook_);
        hook_ = nullptr;
        turned_.store(0);
    }

    // Since the last call; 120 is one notch, away from the user is positive.
    int take() { return turned_.exchange(0); }

private:
    static LRESULT CALLBACK on_message(int code, WPARAM removed, LPARAM data)
    {
        auto* m = reinterpret_cast<MSG*>(data);
        if (code == HC_ACTION && m->message == WM_MOUSEWHEEL) {
            if (removed == PM_REMOVE) // a message can be looked at several times before that
                turned_.fetch_add(GET_WHEEL_DELTA_WPARAM(m->wParam));
            m->message = WM_NULL;
        }
        return CallNextHookEx(nullptr, code, removed, data);
    }

    HHOOK hook_ = nullptr;
    static inline std::atomic<int> turned_{0};
};
