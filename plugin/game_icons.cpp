#include "game_icons.hpp"
#include "ttpf.h"
#include <shellapi.h>
#include <algorithm>
#include <cmath>

namespace {
struct Key { uint32_t item; uint64_t texture; };
constexpr Key keys[] = {
#include "icon_keys.inl"
};

struct Image { uint32_t w = 0, h = 0; std::vector<uint32_t> px; }; // RGBA

uint32_t alpha(uint32_t c) { return c >> 24; }

// Cuts off the clear border. The places in src/weapons.txt are measured on the result.
Image trimmed(const ttpf::Picture& p)
{
    int x0 = p.width, y0 = p.height, x1 = 0, y1 = 0;
    for (int y = 0; y < p.height; ++y)
        for (int x = 0; x < p.width; ++x)
            if (alpha(p.bgra[size_t(y) * p.width + x]) > 24) {
                x0 = std::min(x0, x), x1 = std::max(x1, x + 1);
                y0 = std::min(y0, y), y1 = std::max(y1, y + 1);
            }
    Image out;
    if (x0 >= x1)
        return out;
    out.w = uint32_t(x1 - x0), out.h = uint32_t(y1 - y0);
    out.px.reserve(size_t(out.w) * out.h);
    for (int y = y0; y < y1; ++y)
        for (int x = x0; x < x1; ++x) {
            const uint32_t c = p.bgra[size_t(y) * p.width + x];
            out.px.push_back((c & 0xFF00FF00) | (c >> 16 & 0xFF) | (c & 0xFF) << 16);
        }
    return out;
}

// Averages the source area under each pixel, colours weighted by alpha.
Image fitted(const Image& in, double max_w, double max_h)
{
    const double k = std::min({max_w / in.w, max_h / in.h, 1.0});
    Image out;
    out.w = std::max(1u, uint32_t(std::lround(in.w * k))), out.h = std::max(1u, uint32_t(std::lround(in.h * k)));
    const double sx = double(in.w) / out.w, sy = double(in.h) / out.h;
    for (uint32_t y = 0; y < out.h; ++y)
        for (uint32_t x = 0; x < out.w; ++x) {
            double sum[4]{}, area = 0;
            for (uint32_t v = uint32_t(y * sy); v < in.h && v < (y + 1) * sy; ++v)
                for (uint32_t u = uint32_t(x * sx); u < in.w && u < (x + 1) * sx; ++u) {
                    const double part = (std::min<double>(u + 1, (x + 1) * sx) - std::max<double>(u, x * sx)) *
                                        (std::min<double>(v + 1, (y + 1) * sy) - std::max<double>(v, y * sy));
                    const uint32_t c = in.px[size_t(v) * in.w + u];
                    const double a = alpha(c) * part;
                    for (int i = 0; i < 3; ++i)
                        sum[i] += (c >> (8 * i) & 0xFF) * a;
                    sum[3] += a, area += part;
                }
            uint32_t c = 0;
            if (sum[3] > 0) {
                for (int i = 0; i < 3; ++i)
                    c |= std::min(255u, uint32_t(sum[i] / sum[3] + 0.5)) << (8 * i);
                c |= std::min(255u, uint32_t(sum[3] / area + 0.5)) << 24;
            }
            out.px.push_back(c);
        }
    return out;
}

bool is_file(const std::wstring& path)
{
    const DWORD a = GetFileAttributesW(path.c_str());
    return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}

// The folder of a file, or one of the folders above it.
std::wstring store_near(std::wstring path)
{
    for (int i = 0; i < 5; ++i) {
        const auto cut = path.find_last_of(L"/\\");
        if (cut == path.npos)
            break;
        path.resize(cut);
        if (auto store = path + L"\\data\\ttdb\\ui\\ttdb_ui.ttpf"; is_file(store))
            return store;
    }
    return {};
}
} // namespace

std::wstring find_ui_store()
{
    // vodka.exe run "<game folder>\game.exe" ...; some runners sit in the game folder themselves.
    int count = 0;
    std::wstring found;
    if (wchar_t** args = CommandLineToArgvW(GetCommandLineW(), &count)) {
        for (int i = 1; i < count && found.empty(); ++i)
            if (is_file(args[i]))
                found = store_near(args[i]);
        LocalFree(args);
    }
    wchar_t own[4096]{};
    if (found.empty() && GetModuleFileNameW(nullptr, own, 4096) < 4096)
        found = store_near(own);
    if (found.empty() && GetCurrentDirectoryW(4096, own) < 4096)
        found = store_near(std::wstring(own) + L"\\");
    return found;
}

void GameIcons::load(const std::wstring& store)
{
    if (store.empty()) {
        error = "ttdb_ui.ttpf not found";
        return;
    }
    if (!ttpf::open(store, &error)) {
        if (error.empty())
            error = "ttdb_ui.ttpf cannot be read";
        return;
    }
    struct Made { uint32_t item; Image big, fit; };
    std::vector<Made> made;
    std::string why;
    for (const Key& key : keys) {
        ttpf::Picture p;
        if (!ttpf::decode(key.texture, &p, 1, &why))
            continue;
        Image big = trimmed(p);
        if (!big.w)
            continue;
        Image fit = fitted(big, 176, 70);
        made.push_back({key.item, std::move(big), std::move(fit)});
    }
    ttpf::close();
    if (made.empty()) {
        error = "no pictures: " + why;
        return;
    }
    std::stable_sort(made.begin(), made.end(), [](const Made& a, const Made& b) { return a.fit.h > b.fit.h; });
    atlas.assign(size_t(side) * rows, 0);
    uint32_t x = 0, y = 0, row = 0;
    for (const Made& m : made) {
        if (x + m.fit.w + 2 > side)
            x = 0, y += row + 2, row = 0;
        if (y + m.fit.h > rows)
            break;
        for (uint32_t v = 0; v < m.fit.h; ++v)
            std::copy_n(&m.fit.px[size_t(v) * m.fit.w], m.fit.w, &atlas[size_t(y + v) * side + x]);
        entries.push_back({m.item, x, y, m.fit.w, m.fit.h, m.big.w, m.big.h, uint32_t(full.size())});
        full.insert(full.end(), m.big.px.begin(), m.big.px.end());
        x += m.fit.w + 2, row = std::max(row, m.fit.h);
    }
}
