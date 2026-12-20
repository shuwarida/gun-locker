// Finds vodka's USER_UNLOCKED, the byte its F6 key toggles. The runner reads it every
// frame: while it is 1 the mouse is free and the system arrow is shown, as on the map.
#pragma once
#include <windows.h>
#include <cstdint>
#include <cstring>

// The code looked for is mnk.rs hides_cursor():
//   !MENU_OPEN && !USER_UNLOCKED && (CAPTURED && !MENU_OPEN || ...)
// Returns nullptr unless it occurs exactly once and reads the same MENU_OPEN both times.
inline volatile char* find_unlock_flag(uint8_t* base)
{
    static constexpr int ANY = -1;
    static constexpr int code[] = {
        0x0F, 0xB6, 0x05, ANY, ANY, ANY, ANY, 0x84, 0xC0, 0x75, 0x0B, // 0: MENU_OPEN
        0x0F, 0xB6, 0x05, ANY, ANY, ANY, ANY, 0x84, 0xC0, 0x74, 0x08, // 11: USER_UNLOCKED
        0x31, 0xC0, 0x48, 0x83, 0xC4, 0x20, 0x5E, 0xC3,               // 22: return false
        0x0F, 0xB6, 0x05, ANY, ANY, ANY, ANY, 0x84, 0xC0, 0x74, ANY,  // 30: CAPTURED
        0x0F, 0xB6, 0x05, ANY, ANY, ANY, ANY, 0x84, 0xC0,             // 41: MENU_OPEN
    };
    constexpr size_t len = sizeof code / sizeof code[0];
    const auto* nt = reinterpret_cast<IMAGE_NT_HEADERS64*>(base + reinterpret_cast<IMAGE_DOS_HEADER*>(base)->e_lfanew);
    const auto* sections = IMAGE_FIRST_SECTION(nt);
    const auto target = [](uint8_t* at) { // of "movzx eax, byte ptr [rip + x]"
        int32_t x;
        std::memcpy(&x, at + 3, 4);
        return at + 7 + x;
    };
    uint8_t* found = nullptr;
    for (int s = 0; s < nt->FileHeader.NumberOfSections; ++s) {
        if (!(sections[s].Characteristics & IMAGE_SCN_MEM_EXECUTE) || sections[s].Misc.VirtualSize < len)
            continue;
        uint8_t* p = base + sections[s].VirtualAddress;
        for (uint8_t* end = p + sections[s].Misc.VirtualSize - len; p <= end; ++p) {
            size_t i = 0;
            while (i < len && (code[i] == ANY || code[i] == p[i]))
                ++i;
            if (i < len || target(p) != target(p + 41))
                continue;
            if (found)
                return nullptr;
            found = p;
        }
    }
    if (!found)
        return nullptr;
    uint8_t* flag = target(found + 11);
    for (int s = 0; s < nt->FileHeader.NumberOfSections; ++s) {
        const uint8_t* start = base + sections[s].VirtualAddress;
        if ((sections[s].Characteristics & IMAGE_SCN_MEM_WRITE) && flag >= start && flag < start + sections[s].Misc.VirtualSize)
            return reinterpret_cast<volatile char*>(flag);
    }
    return nullptr;
}
