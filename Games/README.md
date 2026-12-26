# Games

Everything below `Games/<system>/` is copied into the image at build time
and ends up in `/roms/<system>/` on the device (see `board/pi1/post-build.sh`).

Local ROM files are git-ignored; only the directory structure (`.gitkeep`)
and this README are tracked.

| Folder | System | Core | BIOS needed |
| ------ | ------ | ---- | ----------- |
| `gb/`    | Game Boy        | Gambatte | no |
| `gbc/`   | Game Boy Color  | Gambatte | no |
| `nes/`   | Nintendo Entertainment System | QuickNES | no |
| `snes/`  | Super Nintendo Entertainment System | Snes9x 2002 | no |
| `megadrive/` | Sega Mega Drive | PicoDrive | no |

### Sega Mega Drive

PicoDrive, because it is the core that runs full speed on an ARM1176 —
RetroPie uses it as the default on the Pi 1 / Pi 0 and only recommends
Genesis Plus GX from the Pi 2 on. It is built with ARM assembly enabled
(Cyclone for the 68000, DrZ80 for the Z80), which is where the speed comes
from.

Drop ROMs in here: `.gen`, `.md`, `.smd`, `.bin`, `.zip`. **No BIOS** is
required. (Sega CD, Master System and 32X also work in this core, but their
systems are deliberately not offered in EmulationStation; Sega CD would
additionally need BIOS images.)

## Adding a system

1. Create `Games/<name>/` with a `.gitkeep`.
2. Add a `<system>` entry to `es_systems.cfg` pointing `/roms/<name>` at
   the right libretro core in `/usr/lib/libretro/`.
3. Rebuild with `./build.sh`.

The directory must exist in `Games/`, otherwise `post-build.sh` will not
create `/roms/<name>/` in the image.
