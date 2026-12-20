// ViceHook runs this plugin too (a "VISE plugin" in its terms). The script draws the window itself
// under VISE; ViceHook's script host cannot, so there the script sends what to draw, see
// src/vicehook.luau, and this draws it every frame with ViceHook's own functions.
#pragma once
#include <windows.h>
#include <charconv>
#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

class ViceHook {
public:
    // Looks the functions up by name, so nothing here is needed under VISE. VISE has a small
    // ViceHook.dll of its own: that one does not count.
    ViceHook()
    {
        module_ = GetModuleHandleW(L"ViceHook.dll");
        if (!module_ || GetModuleHandleW(L"vise_core.dll")) {
            module_ = nullptr;
            return;
        }
        complete_ = find(rect_, "drawRect") & find(text_, "drawTextFont") & find(part_, "drawImagePart") &
                    find(font_, "createFont") & find(mouse_, "getMouseState");
    }

    explicit operator bool() const { return module_ != nullptr; }
    bool complete() const { return complete_; } // false: this ViceHook is too old

    // The mods folder, with a backslash. The plugin's own path may be that of a temporary copy.
    std::wstring folder() const
    {
        wchar_t path[4096]{};
        const DWORD n = GetModuleFileNameW(module_, path, 4096);
        std::wstring s(path, n < 4096 ? n : 0);
        s.resize(s.find_last_of(L'\\') + 1);
        return s;
    }

    // Bit 0 left, bit 1 right.
    unsigned buttons() const
    {
        Mouse m{sizeof m};
        return complete_ && mouse_(&m) ? m.buttons & 3 : 0;
    }

    // The payload of one "gun_locker.draw" event: a JSON string. "+": more follows, ".": the last one.
    void receive(std::string_view json)
    {
        const std::string s = unquoted(json);
        const size_t head = s.find('\n');
        if (head == std::string::npos)
            return;
        std::string_view lines = std::string_view(s).substr(head + 1);
        std::string_view first = std::string_view(s).substr(0, head);
        while (!lines.empty()) {
            const size_t end = lines.find('\n');
            add(lines.substr(0, end));
            lines = end == std::string_view::npos ? std::string_view{} : lines.substr(end + 1);
        }
        if (first.substr(0, 1) != ".")
            return;
        word(first);
        width_ = number(first);
        height_ = number(first);
        shown_.swap(next_);
        next_.clear();
        received_ = GetTickCount64();
    }

    void draw()
    {
        if (!complete_ || shown_.empty() || width_ <= 0 || height_ <= 0 || GetTickCount64() - received_ > 2000)
            return;
        if (fonts_[0] < 0) {
            const std::string dir = utf8(folder() + L"scripts\\gun_locker\\");
            fonts_[0] = font_((dir + "text.ttf").c_str(), 0, FALSE);
            fonts_[1] = font_((dir + "bold.ttf").c_str(), 0, FALSE);
            for (int& f : fonts_)
                f = f < 0 ? 0 : f; // ViceHook's default font
        }
        const float w = width_, h = height_;
        for (const Item& i : shown_) {
            const float* v = i.v;
            if (i.kind == 'R')
                rect_(v[0] / w, v[1] / h, v[2] / w, v[3] / h, i.color);
            else if (i.kind == 'T')
                text_(i.text.c_str(), v[0] / w, v[1] / h, v[2] / h, i.color, 0, fonts_[i.id ? 1 : 0]);
            else
                part_(i.id, v[0], v[1], v[2], v[3], v[4] / w, v[5] / h, v[6] / w, v[7] / h, v[8]);
        }
    }

private:
    struct Mouse { uint32_t size; float x, y; BOOL inside; uint32_t buttons; int32_t wheel; }; // VhMouse
    struct Item { char kind; int id; uint32_t color; float v[9]; std::string text; };

    template <class F> bool find(F& function, const char* name)
    {
        function = reinterpret_cast<F>(GetProcAddress(module_, name));
        return function != nullptr;
    }

    static std::string_view word(std::string_view& line)
    {
        const size_t end = line.find('|');
        const std::string_view found = line.substr(0, end);
        line = end == std::string_view::npos ? std::string_view{} : line.substr(end + 1);
        return found;
    }

    static float number(std::string_view& line)
    {
        const std::string_view s = word(line);
        float value = 0;
        std::from_chars(s.data(), s.data() + s.size(), value);
        return value;
    }

    static uint32_t color(std::string_view& line)
    {
        const std::string_view s = word(line);
        uint32_t value = 0;
        std::from_chars(s.data(), s.data() + s.size(), value, 16);
        return value;
    }

    void add(std::string_view line)
    {
        Item i{};
        const std::string_view kind = word(line);
        if (kind == "R") {
            for (int k = 0; k < 4; ++k)
                i.v[k] = number(line);
            i.color = color(line);
        } else if (kind == "T") {
            for (int k = 0; k < 3; ++k)
                i.v[k] = number(line);
            i.id = static_cast<int>(number(line));
            i.color = color(line);
            i.text = line; // the rest, whatever is in it
        } else if (kind == "P") {
            i.id = static_cast<int>(number(line));
            for (float& v : i.v)
                v = number(line);
        } else {
            return;
        }
        i.kind = kind[0];
        next_.push_back(std::move(i));
    }

    static std::string unquoted(std::string_view s)
    {
        std::string out;
        if (s.size() < 2 || s.front() != '"')
            return out;
        s = s.substr(1, s.size() - 2);
        for (size_t i = 0; i < s.size(); ++i) {
            if (s[i] != '\\' || i + 1 == s.size()) {
                out += s[i];
                continue;
            }
            const char c = s[++i];
            if (c == 'u' && i + 4 < s.size()) {
                unsigned code = 0;
                std::from_chars(s.data() + i + 1, s.data() + i + 5, code, 16);
                i += 4;
                const wchar_t wide[2] = {static_cast<wchar_t>(code), 0};
                out += utf8(wide);
            } else {
                out += c == 'n' ? '\n' : c == 't' ? '\t' : c == 'r' ? '\r' : c;
            }
        }
        return out;
    }

    static std::string utf8(const std::wstring& s)
    {
        std::string out(WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0, nullptr, nullptr), 0);
        WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), out.data(), static_cast<int>(out.size()), nullptr, nullptr);
        return out;
    }

    HMODULE module_ = nullptr;
    bool complete_ = false;
    void (*rect_)(float, float, float, float, uint32_t) = nullptr;
    void (*text_)(const char*, float, float, float, uint32_t, int, int) = nullptr;
    void (*part_)(int, float, float, float, float, float, float, float, float, float) = nullptr;
    int (*font_)(const char*, int, BOOL) = nullptr;
    BOOL (*mouse_)(Mouse*) = nullptr;
    int fonts_[2] = {-1, -1};
    float width_ = 0, height_ = 0;
    uint64_t received_ = 0;
    std::vector<Item> next_, shown_;
};
