// Saves what the plugin makes of the game's pictures, for measure_icons.py and tests/test.py.
// usage: dump_icons <ttdb_ui.ttpf> <out file>
// File: entry count, the entries, the atlas, the full-size pixels; all as in game_icons.hpp.
#include "../plugin/game_icons.hpp"
#include <cstdio>

int wmain(int argc, wchar_t** argv)
{
    if (argc < 3)
        return 1;
    GameIcons icons;
    const auto start = GetTickCount64();
    icons.load(argv[1]);
    std::printf("%zu pictures in %llu ms, %zu KB full size %s\n", icons.entries.size(), GetTickCount64() - start,
                icons.full.size() / 256, icons.error.c_str());
    FILE* f = nullptr;
    if (!icons.error.empty() || _wfopen_s(&f, argv[2], L"wb"))
        return 1;
    const uint32_t count = uint32_t(icons.entries.size());
    std::fwrite(&count, 4, 1, f);
    std::fwrite(icons.entries.data(), sizeof(GameIcons::Entry), count, f);
    std::fwrite(icons.atlas.data(), 4, icons.atlas.size(), f);
    std::fwrite(icons.full.data(), 4, icons.full.size(), f);
    std::fclose(f);
}
