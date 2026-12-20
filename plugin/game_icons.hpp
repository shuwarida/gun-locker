// Takes the gun pictures out of the player's own copy of the game: the mod ships none.
// Nothing is written to disk. The script reads the result with vise.memory.read.
#pragma once
#include <windows.h>
#include <cstdint>
#include <string>
#include <vector>

struct GameIcons {
    static constexpr uint32_t side = 1024; // of the canvas the script draws from
    static constexpr uint32_t rows = 920;  // the rest of it belongs to the script's own pictures

    // The script reads this layout too, see load_pictures() in src/window.luau.
    // One picture: where its small copy is in `atlas` and where its full-size pixels start in `full`.
    struct Entry { uint32_t item, x, y, w, h, full_w, full_h, full_at; };

    std::vector<Entry> entries;
    std::vector<uint32_t> atlas; // RGBA, side * rows
    std::vector<uint32_t> full;  // RGBA
    std::string error;           // empty: fine

    // Takes about a second: run it on a thread of its own.
    void load(const std::wstring& store);
};

// ttdb_ui.ttpf of the game this runner was started with; empty if it is not found.
std::wstring find_ui_store();
