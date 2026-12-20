# Gun Locker for GTA VI

Jason's and Lucia's whole weapon locker, anywhere, on `B`. Drag guns to quick slots 1–0 and pull them out with the number keys. Attachments, ammo and magazines stay on every gun.

![The locker window](https://raw.githubusercontent.com/shuwarida/gun-locker/main/docs/screenshot.jpg)

## Requirements

- GTA VI 1.0.2.1 on the [vodka](https://github.com/skuza-oss/vodka) runner
- one of the two:
  - [VISE](https://github.com/letilav0/VISE) 0.9.0 with its Luau plugin
  - [ViceHook](https://github.com/0x000NULL/vicehook) 0.18.1 or newer with its script host, `ViceLuau.asi` (tested with 0.27.1)

Other runners have not been tested. If the mod does not recognize the runner build, it draws its own cursor.

## Installation

**VISE.** Unpack the release archive into the folder with `vodka.exe`, so that its `plugins` and `scripts` folders join the ones already there, then restart the game.

**ViceHook.** From the archive, put `plugins\gun-locker.asi` into the `mods` folder, next to `ViceHook.dll`, and `scripts\gun_locker.luau` into `mods\scripts`, then restart the game.

To remove the mod, close the game and delete `gun-locker.asi`, `gun_locker.luau` and the folder `gun_locker` next to it. The guns stay in the game's own locker.

## Controls

| Action | Result |
|---|---|
| `B` | open or close the locker |
| drag a gun to a slot | put it in that quick slot |
| drag it from a slot to the grid | clear the slot |
| `1`–`0` over a gun in the window | put it in that slot |
| `1`–`0` during play | take the gun out, press again to lower it |
| right-click | add to favorites or remove |
| wheel, scroll bar, `PgUp`, `PgDn`, arrows | scroll |

## Good to know

- The character carries one gun at a time. A second one, for example picked up from the ground, goes to the locker by itself after about 1.5 seconds.
- Jason and Lucia have separate lockers and slots.
- Grenades and consumables are left alone.
- Guns are never deleted or created: the mod moves the same inventory item that the game itself uses. Still, back up your save before trying any mod.
- The mod is for the single-player story.
- If something goes wrong, look for `[gun-locker]` lines in `vise.log`, or in `mods\ViceHook.log` under ViceHook.

## No game files inside

The archive contains no pictures from the game. The plugin reads the gun icons from your own copy (`data\ttdb\ui\ttdb_ui.ttpf`) into memory when the game starts. Attachments on the icons are drawn by the mod, so they look the same for every brand.

## Building

Needs Visual Studio 2022 with C++, Python 3 with Pillow and the VISE SDK.

1. `build.cmd <VISE>\sdk\include` builds the plugin.
2. `python build.py` builds the script and packs the release archive into `build\`.
3. `python tests\test.py <luau.exe> <folder for pictures>` runs the mod against a fake game.

| Path | Contents |
|---|---|
| `src\model.luau` | inventory and rules |
| `src\window.luau` | window, mouse, drawing |
| `src\vicehook.luau`, `plugin\vicehook.hpp` | drawing under ViceHook |
| `src\weapons.txt`, `src\parts.txt` | names of guns and attachments |
| `plugin\` | cursor, wheel, reading the icons, fonts |
| `tools\` | scripts that made the fonts and the attachment pictures |

## Credits

- [VISE](https://github.com/letilav0/VISE): the script runtime and the table of icon keys
- [Kerosene](https://github.com/ACDevkit/Kerosene): the reader of the game's textures and the names of attachments
- [bcpack-rs](https://github.com/Ahmet-Dedeler/bcpack-rs) by Ahmet Dedeler and [silicon-rans](https://github.com/microsoft/silicon-rans) by Microsoft: the texture decoding that reader is based on
- [Sofia Sans](https://github.com/lettersoup/Sofia-Sans): the font

Their licenses are in `licenses\`; the code of this mod is under the [MIT License](LICENSE).

Not affiliated with or endorsed by Rockstar Games or Take-Two Interactive.
