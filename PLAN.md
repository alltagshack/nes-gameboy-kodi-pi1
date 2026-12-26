# Objective

- Rebuild branch pi1_with_kodi as a Buildroot image for Raspberry Pi 1 and
  Raspberry Pi Zero (ARMv6, 32-bit) that boots into EmulationStation, with
  Kodi 21 selectable from the ES main menu.
- Replace the ageing RetroPie images for Pi 1 / Pi 0 with a fast-booting,
  current-code/current-kernel system, and match RetroPie's armv6 emulator
  and RetroArch defaults so NES/SNES run at full speed with sound.

# Requirements

- Target: Raspberry Pi 1 B+ (512 MB), ARM 32-bit; not Orange Pi Zero 2W.
- EmulationStation starts at boot; Kodi available via “KODI MEDIA CENTER”.
- Kodi only on 512-MB hardware; runtime guard must block it on 256-MB boards.
- Stay on Kodi 21.3 (Buildroot default), optimize rather than port older Kodi.
- Remove project files that make no sense for ARM32 Pi1; reuse source/host builds where sensible.

# Decisions

- Base on upstream buildroot/configs/raspberrypi_defconfig (ARMv6 Bootlin glibc, RPi kernel fork bcmrpi, FAT boot + ext4 root).
- Use eudev instead of mdev for Kodi GBM/libinput and SDL2/libudev.
- ES main-menu entry is the Kodi entry point; Kodi is not started at boot.
- Kodi wrapper maps exit codes: 64 → 11 (shutdown), 66 → 10 (reboot), 65 → relaunch, 0 → normal exit.
- Kodi RAM guard threshold: MemTotal < 300000 kB.
- Boot memory split changed to gpu_mem_256=32, gpu_mem_512=64, gpu_mem_1024=64; VC4 KMS uses CMA.
- Use dtoverlay=vc4-kms-v3d,cma-96 to leave RAM for Kodi on 512 MB.
- Force 720p with video=HDMI-A-1:1280x720@60D; disable console cursor.
- Use BR2_PACKAGE_PYTHON3_PY_PYC=y because Kodi rejects PYC_ONLY.
- RetroArch uses RGUI instead of Ozone.
- Drop unused ES deps Boost/Eigen/PugiXML; keep VLC and Mesa.

## Decisions added for the RetroPie-parity / performance pass

- Diagnosed from the tested (pre-17.11.) image: it ran `fceumm` and
  `libretro/snes9x` (= snes9x2010) — neither is RetroPie's default on
  armv6 — and RetroArch ran without `video_threaded`. That is the reason
  NES/SNES were jerky; the graphics stack itself (KMS + Mesa + GLES) is
  identical to current RetroPie images.
- Cores follow RetroPie's armv6 defaults: NES = QuickNES, SNES =
  snes9x2002, GB/GBC = Gambatte. Mega Drive stays out.
- snes9x2002 is built with `ARM_ASM=1` and `-Wa,-mimplicit-it=thumb`
  exactly like RetroPie's `lr-snes9x2002.sh`; without `ARM_ASM=1` the
  core silently uses the slow generic C PPU/GFX/tile files.
- Core CFLAGS are passed as an *environment* variable in front of `$(MAKE)`.
  A make command-line `CFLAGS=...` would override the core Makefile's own
  `CFLAGS += ...` and drop `-D__LIBRETRO__` and `-fPIC` (verified with a
  minimal make test).
- QuickNES is built like RetroPie: plain `make`, only `-lm` added. The
  old `-DHAVE_NTSC_FILTER -DHAVE_HDPACK -DHAVE_ASPRINTF -DINLINE=inline`
  defines are not referenced anywhere in the QuickNES sources.
- `video_threaded = true` and `audio_out_rate = 48000` in
  `etc/retroarch.cfg`, mirroring RetroPie's `configure_retroarch`.
- `configs/pi1_es_kodi_defconfig` is a *minimal* defconfig again (it had
  been overwritten with a full 5172-line `.config`). `build.sh` no longer
  runs `make olddefconfig` or `sed BR2_LEGACY`.
- Root cause of the old `BR2_LEGACY=y` hack: Buildroot's
  `Config.in.legacy` still defines `BR2_PACKAGE_LIBFREEIMAGE` with
  `select BR2_LEGACY`, and our custom package re-uses that symbol name, so
  enabling FreeImage always set `BR2_LEGACY=y` — which makes
  `Makefile.legacy` abort every make run. `build.sh` now removes that
  obsolete legacy block instead of patching `.config`.
- `package/Config.in` deleted: `build.sh` only ever copies
  `package/*/` directories, so that file was never included by Kconfig.
- `build.sh` tracks the custom package dirs it synced
  (`buildroot/.pi1-synced-packages`) and removes them again when they
  disappear from this repo; otherwise stale dirs and Kconfig entries
  survive a package removal (that is how `libretro-genesis-plus-gx`
  lingered).
- `BR2_PACKAGE_KODI_PERIPHERAL_JOYSTICK=y` — without it Kodi sees no
  gamepads and `es-input-to-kodi.py` is pointless.
- **No DHCP and no SSH server.** `BR2_SYSTEM_DHCP="eth0"` made Buildroot's
  `ifupdown-scripts` write `wait-delay 15` for eth0 into
  `/etc/network/interfaces`, and busybox `ifup` honours it — booting
  without a cable blocked `S40network` for up to 15 s. Both that and
  `BR2_PACKAGE_DROPBEAR=y` were removed; only loopback is configured now.
  Logs are read from the SD card.
- Pi Zero device trees added (`bcm2708-rpi-zero`, `bcm2708-rpi-zero-w`);
  without them a Pi Zero cannot boot at all.
- `start-emulationstation` now uses one glob-based wait per device group
  with a shared deadline (max 5 s + 2 s + 2 s) instead of three
  independent 10-second loops (max 30 s).
- First full build reached 95 % (kodi, emulationstation, dropbear,
  libfreeimage, gambatte all built and installed) and then failed in
  `libretro-snes9x2002`, only in `src/gfx16.c`, with 32
  `-Wincompatible-pointer-types` diagnostics. GCC 14 (Bootlin
  `arm-linux-gcc … 14.3.0`) made that diagnostic an *error*; RetroPie
  builds the same core with GCC 10 where it is only a warning. The
  mismatch is `int` vs `unsigned int` in the second parameter of the tile
  renderer function pointers — ABI-identical on ARM EABI. Fixed with
  `-Wno-error=incompatible-pointer-types` (kept as warnings, not silenced)
  in `package/libretro-snes9x2002/libretro-snes9x2002.mk`.
- **QuickNES had silently never been built.** Buildroot derives both the
  Kconfig symbol and the make variable prefix from the package directory
  name (`pkg-generic.mk`: `$(2)_KCONFIG_VAR = BR2_PACKAGE_$(2)`), and this
  package spelled them `LIBRETRO_QUICKES` (no N) in *both* `Config.in` and
  `libretro-quicknes.mk` while the directory is `libretro-quicknes`.
  Buildroot checked `BR2_PACKAGE_LIBRETRO_QUICKNES`, found nothing, and
  skipped the package without any warning — hence no build directory, no
  log line and no `.so`, even though `.config` said `=y`. Renamed to
  `LIBRETRO_QUICKNES` in all three places (`Config.in`, `.mk`,
  defconfig). `build.sh` now validates every custom package's symbol and
  `.mk` `_VERSION` variable against the directory name and aborts on a
  mismatch, so this failure mode can no longer pass silently.
- Not a bug, just a wrong check path: dropbear installs
  `/usr/sbin/dropbear` plus `etc/init.d/S50dropbear`, not `/usr/bin/`.
- Not a bug either: `usr/bin/es-input-to-kodi.py` is supposed to be in the
  image (it is part of the overlay).
- **C64 core is Frodo, not VICE.** VICE reaches only about a third of full
  speed on an ARM1176 (RetroPie forum report: "Vice is running 30 %
  without CRT emulation for at least C64"). Frodo's default
  `EMUTYPE=frodo` uses *line-based timing* instead of cycle-accurate
  emulation and its default `frodo_resolution` is already the smallest
  option (384x288), which is what makes it usable here. Picked
  `tzubertowski/libretro-frodo` @ `e2de119`.
  **Superseded (21 Dec 2026):** Frodo also does not reach full C64 speed
  (audible in the SID), so C64 was dropped entirely and
  `package/libretro-frodo/` was **deleted from the tree** — only the
  disabled `libretro-vice` package remains as a placeholder.
- **Frodo needs no BIOS files**: `Src/Kernal_ROM.h`, `Src/Basic_ROM.h`,
  `Src/Char_ROM.h`, `Src/1541_ROM.h` are raw byte arrays compiled into the
  core (`static const uint8 builtin_kernal_rom[]`), and `Prefs` has no ROM
  path at all. `Games/c64/system/` (now deleted with the C64 removal) was
  kept only for a possible future VICE switch — VICE does read
  `kernal.rom`/`basic.rom`/`chargen.rom` from `/roms/c64/system/`. The ROMs
  themselves could not be fetched here (SourceForge serves HTML to curl,
  VICE is not in the Debian/Ubuntu archives).
- Frodo's `Src/libretro-common` is a **git submodule**; without
  `LIBRETRO_FRODO_GIT_SUBMODULES = YES` the build fails on
  `boolean.h: No such file or directory` and `file/file_path.h`.
- **Home-made gamepads need a generated buttonmap.** peripheral.joystick
  resolves a device through its own database; for an unknown device
  `CButtonMapper::GetFeatures()` returns an empty feature list
  (`DeriveFeatures()` has nothing to derive from) and *no button works at
  all*.
- **Kodi finds that file by NAME only** — `JustABunchOfFiles.cpp`:
  `resourcePath = m_strResourcePath + "/" + Provider() + "/" +
  RootFileName(device) + ".xml"`, with `RESOURCE_XML_FOLDER = "xml"`, i.e.
  `userdata/addon_data/peripheral.joystick/resources/buttonmaps/xml/<provider>/<name>.xml`.
  The first attempt (`esmap-*.xml`, flat in `buttonmaps/`) was therefore
  invisible to Kodi no matter what was inside it. `RootFileName()` =
  `MakeSafeUrl(name)[:50]` + `_v%04X_p%04X` + `_Nb` + `_Nh` + `_Na` + `_N`.
  The generator reproduces it byte-for-byte — verified against three of
  Kodi's own shipped files (`USB_GamePad_v0E8F_p3013_16b_4a.xml`,
  `Generic_USB_Joystick_v0079_p0006_12b_1h_5a.xml`,
  `8Bitdo_Zero_GamePad_v0A12_p0001_16b_8a.xml`).
- `es-input-to-kodi` was rewritten from busybox-awk to **Python 3**
  (`es-input-to-kodi.py`): Python3 is already in the image for Kodi, and it
  can call the *same ioctls* Kodi's udev driver uses (`EVIOCGBIT(EV_KEY)`
  over `KEY_UP..KEY_DOWN` + `BTN_MISC..KEY_MAX`, `EVIOCGBIT(EV_ABS)` over
  `0..ABS_MISC-1` with `max > min`, USB `idVendor`/`idProduct`), so the
  counters are never guessed. `SetHatCount()` is never called by that
  driver → `hatcount` is always 0. Four files per device are written
  (`udev`/`linux` × with/without `_v…_p…`). If no kernel device matches the
  ES `deviceName`, no buttonmap is written and the warning lists every
  device Kodi *can* see, so the mismatch shows up in
  `/root/.kodi/kodi.out.log` instead of failing silently.
- **A qemu-arm libretro harness** (`/tmp/opencode/libtest.c`, not in the
  repo) loads a core with `dlopen`, feeds it a real ROM and runs N frames —
  no display needed. That is what turned "games don't start" from a guess
  into a measurement, and it is how the next two bugs were found.
- **SNES: `ARM_ASM` must stay 0.** With `ARM_ASM=1` (RetroPie's armv6
  setting) every run dies with SIGSEGV in `S9xUpdateScreen()` — only
  `gfx16.c` is compiled in that mode. 15 runs × 120 frames:
  `ARM_ASM=1 → 0 OK / 15 segfault`, `ARM_ASM=0 → 15 OK / 0 segfault`.
  Dropping `-Wa,-mimplicit-it=thumb` changed nothing (still 15/15) and the
  object is plain ARM (`push {r4, r5, lr}`), so it is not an assembler-mode
  problem; gdb shows a wild pointer (base `0x41907000`, counter
  `0xffe00307`). The `non_zero is used uninitialized` warning is a false
  positive — the variable is a `"+r"` output of the asm. Kept the portable
  C path; if SNES turns out too slow on the Pi, debug `gfx16.c`, do not
  blindly re-enable the flag.
- **Frodo: `NOLIBCO=1` must NOT be used.** `libretro.cpp` only includes
  `Prefs.h` inside `#ifdef NO_LIBCO` while using `ThePrefs` unconditionally
  (line 288) — that is what forced `NOLIBCO=1` at first. But that define
  stops `mainThread`/`emuThread` from being defined while other translation
  units still reference them, the unix LDFLAGS have no `--no-undefined`, so
  the link *succeeds* and `dlopen()` later fails with
  `undefined symbol: mainThread`. Fixed by force-including `Prefs.h`
  (`CXXFLAGS += -include Prefs.h`) and keeping the upstream libco path.
  Both fixes verified under qemu: SNES 15/15, Frodo loads `.d64` and `.prg`.
- **Kodi finds a buttonmap by its *content*, never by its filename.**
  `CJustABunchOfFiles` indexes `std::map<CDevice, CButtonMap*>`; the key is
  the `<device>` element parsed out of the file, compared against the live
  joystick with `CDevice::operator<()`, which requires **all eight** fields
  to be equal: `Name Provider VendorID ProductID ButtonCount HatCount
  AxisCount Index`. `RootFileName()` only matters when *creating* a file,
  not when looking one up — several rounds were spent on it for nothing.
- **Why an unmatched buttonmap produces exactly "New controller detected".**
  Without a match the only surviving features are the two **motor** features
  from `CDatabaseJoystickAPI`. `CAddonButtonMap::CreateLookupTable()` has
  `default: break` for `JOYSTICK_FEATURE_TYPE_MOTOR`, so `m_driverMap` stays
  empty, `IsEmpty()` is true, and `InputHandling.cpp:121` opens the dialog.
  So the dialog is a reliable symptom of "device record mismatch", not of a
  missing keymap.
- **The active interface is `linux`, not `udev` — and that changes
  everything.** `kodi.log` says `Enabling joystick interface "linux"`
  (`SETTING_LINUX_DRIVER` index 0 = `LINUX` is the addon default;
  `-DHAVE_LIBUDEV=1` only compiles the udev driver in, it does not select
  it). `CJoystickInterfaceLinux::ScanForJoysticks()` scans
  **`/dev/input/js*`** — not `event*` — with `JSIOCGAXES`,
  `JSIOCGBUTTONS`, `JSIOCGNAME(128)`, and calls only `SetName`,
  `SetButtonCount`, `SetAxisCount`. So the record Kodi looks for is
  `provider="linux"`, **no `vid`/`pid`** (`IsVidPidKnown()` stays false),
  `hatcount=0`, counters from the js node. Everything the script had built
  from `event*` + `udev` was aimed at the wrong driver.
- **A device name is not unique, so "first GUID match" picks the wrong
  node.** The Adafruit pad exposes `event0` (119 buttons) *and* `event1`
  (32 buttons / 13 axes) with the same name and the same VID/PID — the
  GUID cannot tell them apart, and `sorted(glob(...))` returns `event0`
  first. Only the js node is the instance Kodi uses. Fixed by making
  `/dev/input/js*` the primary source (`probe_js`/`find_js_devices`) and
  keeping `event*` only as the `udev` fallback.
- **`EVIOCGABS` is `_IOR`, i.e. read-only.** The script used
  `_IOC_READ|_IOC_WRITE`; the kernel rejects the direction with `-ENOTTY`,
  and `except (IOError, OSError): continue` swallowed it — so **every axis
  count came out 0** while Kodi reported 13. A silent `continue` in a
  capability probe is indistinguishable from "device has no axes"; the log
  comparison against `Initialized joystick …` is what exposed it.
- **The controller profile must be `game.controller.default`, not the one
  a manual configuration produced.** `GetAppearance()` falls back to
  `buttonMap.size() == 1`, but `CDatabaseJoystickAPI` always contributes
  `game.controller.default`, so a file declaring `game.controller.snes`
  makes the accumulated size **2** → the fallback fails → `controllerId = ""`
  → `GetFeatures()` finds nothing → `Buttonmap not found`. The hand-written
  file worked only because Kodi had set the appearance separately. Hence
  the script writes both `<appearance id="game.controller.default"/>` and
  `<controller id="game.controller.default">`.
- **Two field-level bugs made the record never match.**
  1. *Button count*: `JoystickUdev::GetProperties()` counts **every** bit in
     `0..KEY_MAX-1` into a `std::map`; the script counted only
     `KEY_UP..KEY_DOWN` + `BTN_MISC..KEY_MAX-1`, silently dropping keys in
     `0..102`/`109..255` (measured: up to 25 buttons short, and 3 keys in
     `0..102` alone turn 5 into 8). One wrong field → no match → no
     features. Verified by rebuilding Kodi's loop in C and comparing against
     Python over 300 synthetic bitmaps (identical, both algorithms).
  2. *VID/PID*: the udev driver reads them from **`EVIOCGID` on the input
     device itself, unconditionally**; the script only did so when
     `bustype == 0003`. `IsVidPidKnown()` is `vid != 0 || pid != 0`.
  Also fixed: `<configuration />` carried no `<appearance id="…"/>` (it only
  worked by accident through `GetAppearance()`'s `buttonMap.size() == 1`
  fallback), and the device name was written into XML unescaped.
- **`/root/.kodi/temp/kodi.log` is ground truth for the record.** Kodi logs
  `Initialized joystick <index>: "<name>", axes: N, hats: N, buttons: N`
  (`JoystickManager.cpp`) — index, axes, hats and buttons straight from the
  source. `es-input-to-kodi.py` now parses the previous run's `kodi.log` and
  uses those values verbatim when present, falling back to its own ioctls
  plus index variants 0..3 on the very first run. `special://profile/` maps
  to `/root/.kodi/userdata/` (`ProfileManager::GetProfileUserDataFolder()`),
  which is where the script writes, and Kodi logs that mapping too.
- **SDL2's joystick GUID does *not* start with the VID/PID.** The layout
  (`SDL_GetJoystickGUIDInfo`, `SDL_joystick.c`) is little-endian:
  `bus | CRC16(name) | vendor | 0 | product | 0 | version | driver-id`.
  Reading bytes 2–3 as the vendor ID reads the **CRC16**, so the GUID match
  can never succeed — it silently fell back to name matching, which is why
  it looked like it worked. EmulationStation itself proves the layout: its
  "Remove CRC-16 encoding from SDL2 2.26+ guids" zeroes hex characters
  4–7, i.e. `guid16[1]`. `parse_guid()` now mirrors SDL's own two-form
  check (standard form only when `bus < 32` and `guid16[3]/guid16[5]` are
  zero, otherwise the "unknown VID/PID" form where bytes 4+ hold the device
  name and vendor/product are 0).
- **EmulationStation writes `<inputList>` as the document root**, with
  `<inputConfig>` children — multiple `<inputConfig>` at top level is not
  well-formed XML. Keyboard `id` attributes are **SDL2 keycodes**
  (`ev.key.keysym.sym`, `SDLK_UP` = 1073741906), not SDL1's 273.
- **Buildroot's overlay never deletes files either.** Removing
  `es-input-to-kodi.sh` from `board/pi1/rootfs-overlay/` left a stale copy
  in `output/target/usr/bin/` (and thus in `sdcard.img`) until it was
  deleted by hand — same class of bug as deselected packages. This now has
  a guard: **Step 1b** in `build.sh` deletes installed files of deselected
  *custom* packages. It derives symbol + file list per package (symbol from
  `Config.in`, files from `INSTALL_TARGET_CMDS`' `$(TARGET_DIR)/…`), so it
  maintains itself. Two of its own bugs were found the hard way:
  - `cfgin="$pkgConfig.in"` parses as `${pkgConfig}.in` — the variable is
    empty, the test is `[ -f ".in" ]`, every package is skipped and the
    step prints nothing at all. Needs `"${pkg}Config.in"`.
  - `BUILDROOT_DIR` was relative while the script `cd`s into it before the
    build, so Step 1b looked for `buildroot/buildroot/.config`, failed the
    `[ -f ]` and skipped silently. It is now absolutised right after the
    initial `cd`, and a missing `.config` prints a warning instead of
    disappearing.
  - The loop must use the *repo's* `package/`, not `buildroot/package/`
    (~1500 entries, several `config` symbols per `Config.in`, so
    `head -1` would pick the wrong symbol and could delete a shared file).
- **C64 autostart branches on the file type**, using Frodo's own
  `IsMountableFile()`: disk/archive images (`IsImageFile` = d64/x64,
  `IsArchFile` = t64/p00/lynx) get `LOAD"*",8,1` + `RUN`; anything else
  (a bare `.prg` is neither, so `create_drive()` returns `NULL`) is written
  directly into `TheC64->RAM` at its load address with **VARTAB (`$2d/$2e`)
  set to the program end** — normally the KERNAL does that during `LOAD`,
  and without it BASIC keeps parsing memory up to its boot-time value as
  program text. Then `RUN` (or `SYS<addr>` for a non-`$0801` load
  address). Delay is 150 `kbd_buf_update` calls, not frames: they arrive
  roughly once per 2–4 video frames.
- **`Emul1541Proc = false`** (and `frodo_1541emul`) as default: selects
  native drives instead of processor-level 1541 emulation, measured ~37×
  cheaper per frame (445 fps idle → 12 fps while loading). Disk loading
  completed within 900 frames afterwards; before, it was still at
  character 14 after 1000.
- **`C64::Reset()` does not call `ResetAutostart()`** — only `C64::Run()`
  does. A runtime reset (from `MOS6510::illegal_op`/`illegal_jump`) is
  therefore invisible to the autostart state machine, which is why an
  early attempt to detect resets via `ResetAutostart` showed nothing.
- **QuickNES upstream bug (not ours):** `Nes_Ppu_Impl::recalc_sprite_max()`
  faults with an unaligned `stmib lr, {r2, r10}` for 11 of 34 ROMs under
  `qemu-arm`. Ruled out as a harness artefact: a page-aligned
  (`posix_memalign(4096)`) ROM buffer crashes identically, and disabling
  the frame copy changes nothing. No mapper/size correlation. Needs a
  hardware check with those specific titles.
- **The harness lives in `tests/libtest.c`** (kept in the repo because
  `/tmp` was wiped once). Two of its own bugs were found and fixed along
  the way: a `*/` inside a C comment block, and `sizeof(buf)` returning 4
  after the buffer became a pointer.
- **Adding a libretro core: Buildroot ships none, and Picodrive needed
  three separate fixes.** `buildroot/package/libretro-*` contains only our
  own packages, so every core is a hand-written `Config.in` + `.mk`.
  Picodrive (`package/libretro-picodrive/`) required, in the order they
  appeared:
  1. **GCC 14's `-Wincompatible-pointer-types`** — with `USE_LIBRETRO_VFS`,
     `file_stream_transforms.h` does `#define FILE RFILE` (necessary: the
     `mp3dec_start(FILE *)` API then really takes an `RFILE *`). It only
     breaks inside static `drmp3_fopen()` in `dr_mp3.h:3362`, which
     picodrive never calls (it uses `drmp3dec_*` only; every
     `drmp3_open_file` reference lives in `dr_libs/tests/`, not built).
     Fixed with `-Wno-error=incompatible-pointer-types`, keeping the
     diagnostic visible — same call as `libretro-snes9x2002`.
  2. **`GNU_STACK … RWE` → `dlopen` refuses.** The ARM assembly
     (`pico/m68kif_cyclone.s`, `cpu/cyclone/Cyclone.s`) has no
     `.note.GNU-stack`, so the linker emitted an executable stack and the
     loader failed with *"cannot enable executable stack as shared object
     requires: Invalid argument"* — which would have failed on the Pi 1
     identically, so it had to be fixed rather than worked around. Fixed
     with `-Wa,--noexecstack` (objects) **and** `-Wl,-z,noexecstack`
     (output). Verified: `GNU_STACK` went `RWE` → `RW`, while
     snes9x2002/quicknes/gambatte never had the segment at all.
  3. **Cross-compilation traps that were checked beforehand and did *not*
     fire:** `Makefile.libretro:669` sets `NO_CONFIG_MAK = yes` (no
     host-detection step), `LD = $(CC)` (link is gcc, and the core is pure
     C — zero `.cpp` — so no libstdc++ dependency), `CFLAGS`/`LDFLAGS` are
     only ever `+=`'d so they can be passed through the environment, and
     the Cyclone generator builds with host `g++` (`CYCLONE_CC ?= gcc`),
     not the cross compiler — otherwise `./cyclone_gen` would have been an
     ARM binary that cannot execute on x86.
- **RetroPie's flags are the reference, not a guess.** For the Pi 1 they
  are `platform=armv-armasm use_fame=0 use_cyclone=1 use_sh2drc=1
  use_svpdrc=1 use_cz80=0 use_drz80=1` (from `lr-picodrive.sh`), with the
  comment *"default on megadrive / mastersystem only on armv6 for
  performance"*. The `armasm` substring is what keeps `NO_ARM_ASM` unset —
  plain `armv` would silently drop the assembly and most of the speed.
  Note this is the **opposite** of `libretro-snes9x2002`, where the ARM
  path was broken with GCC 14; here it was verified instead of assumed:
  10/10 qemu-arm runs of 600 frames, title screen rendering with sound.
- **`qemu-arm` proves stability, never speed.** Its fps (≈370 for
  Picodrive) reflects TCG on the host and says nothing about an ARM1176 —
  only hardware can answer that, same as for the C64/SID question. What it
  *does* prove cheaply is that the hand-written ARM assembly does not
  fault, which is the thing that has bitten twice now (QuickNES,
  snes9x2002).
- **fbcp-ili9341 does not copy the framebuffer, despite its name.** It
  snapshots the screen through **DispmanX** — `vc_dispmanx_display_open()`,
  `vc_dispmanx_snapshot()`, `vc_dispmanx_resource_read_data()` in
  `gpu.cpp`, `target_link_libraries(… bcm_host)`,
  `include_directories(/opt/vc/include)` — and there is not a single
  `/dev/fb0` reference in the whole project. Two blockers here: the image
  runs `vc4-kms-v3d` (the project's own README declares it obsolete on KMS)
  and Buildroot 2026.02 ships **no `rpi-userland` package at all** (the
  `BR2_PACKAGE_RPI_USERLAND` line left in `.config` is a stale comment with
  no Kconfig source behind it). Fixing that would have meant writing an
  `rpi-userland` package *and* switching to `vc4-fkms-v3d`.
- **A tinydrm panel is not a render target.** `CONFIG_TINYDRM_ILI9486=m`
  is already in the kernel (its Kconfig even names the Waveshare 3.5"), and
  `dtoverlay=piscreen,drm` switches the overlay to
  `compatible = "waveshare,rpi-lcd-35"` — so it looks like the free
  solution. But `devm_drm_alloc()` gives the panel its **own DRM device
  with no GPU**, Mesa then falls back to `kms_swrast`, and software GL on
  an ARM1176 is not playable. This was proposed and retracted during the
  session; the accepted design reads the vc4 scanout instead.
- **Reading a KMS scanout: the two traps.**
  1. `drm_mode_getfb()` returns `handle = 0` unless the caller is DRM
     master **or** has `CAP_SYS_ADMIN` (*"GET_FB() is an unprivileged ioctl
     so we must not return a buffer-handle to non-master processes"*,
     `drm_framebuffer.c`). A uid-1000 test on the host showed exactly that;
     the daemon works because it runs as root.
  2. Master acquisition is **not** governed by the open mode.
     `drm_master_open()` (`drm_auth.c`) runs `drm_new_set_master()` for the
     first primary client with no check on `O_RDONLY`/`O_RDWR` — a claim made
     earlier in this document and **wrong**: it had been deduced from the
     GET_FB comment above, which is about the *handle*, not about who becomes
     master. It surfaced as `Error initializing SDL!` in ES, because `kms2fb`
     starts at S15, i.e. before ES, and held the master ES needs for mode
     setting. Fixed with `drmDropMaster()` immediately after `open()`; the FB
     handle still arrives via CAP_SYS_ADMIN. If ES is already up, `kms2fb` is
     a slave and the call is a no-op.
  Also: `drmModePlane` has **no `type` member** (it is an object property
  that has to be looked up), `drmModeFB2` calls the field `pixel_format`
  and not `fourcc`, and the primary plane is not exposed on every driver —
  hence the connector → encoder → `drmModeGetCrtc()` fallback.
- **`hifiberry-dac` has no driver of its own in this kernel.**
  `CONFIG_SND_BCM2708_SOC_HIFIBERRY_DAC=m` has a Kconfig entry but neither
  a `hifiberry_dac.c` nor an `obj-$(…)` line in `sound/soc/bcm/Makefile`;
  the symbol only `select`s `SND_RPI_SIMPLE_SOUNDCARD`. What actually binds
  is `snd-soc-rpi-simple-soundcard` for `compatible = "hifiberry,hifiberry-dac"`
  (alias present in `modules.alias`), plus `snd_soc_pcm5102a` for the codec.
  `dtparam=audio=on` stays **off** so the DAC is the only ALSA card and the
  default is not left to probe order.
- **Buildroot does not track the boot files either.**
  `BR2_PACKAGE_RPI_FIRMWARE_CONFIG_FILE="board/pi1/config.txt"` is read once
  at install time; nothing in the package's stamps changes when the file
  does, so `output/images/rpi-firmware/*.txt` went stale (still the original
  timestamp while the sources were newer) — same class of bug as deselected
  packages and removed overlay files. `build.sh` now drops the
  `rpi-firmware` build directory when either boot file is newer.
  Related: a tarball of our own source has to land in
  `$(DL_DIR)/$(DL_SUBDIR)/` (= `dl/<pkgname>/`), not in `dl/` itself —
  Buildroot skips the download when its target file exists and would keep
  re-using a stale copy.
- **What could be tested without the panel was tested.**
  `tests/test_kms2fb_blit.c` pulls `kms2fb.c` in with `main()` renamed and
  checks the arithmetic that decides the picture: STRETCH fills the panel
  and samples both edges, FIT letterboxes to x=[27..452] (width 426, aspect
  preserved), CROP trims 27 rows top and bottom, `-r` swaps 0x4000→0x0008,
  and 16→16 is an identity copy. The DRM side was exercised against the
  host's `/dev/dri/card0` (i915) with the real ioctls; only
  `CAP_SYS_ADMIN`-gated handle retrieval could not be reproduced as uid
  1000 — the kernel source settles that one.

- **There was no way to get a shell on the device.** `inittab` respawned
  EmulationStation on `tty1` and offered a shell only on `ttyAMA0` (serial,
  not wired up), so panel and audio problems could not be diagnosed at all.
  `BR2_TARGET_GENERIC_GETTY=y` looks like it should provide one, but the
  overlay replaces the skeleton's `inittab` — getty line included — so
  nothing of it survives. Added `tty2::askfirst:/bin/sh` and
  `tty3::askfirst:/bin/sh`: `Ctrl+Alt+F2` now gives a root shell (empty
  password), `Ctrl+Alt+F1` returns to ES. VT switching is done by the
  kernel, so ES hands the DRM master over and gets it back — and `kms2fb`
  is unaffected either way, because it opens the DRM device read-only and
  never held the master.
- **Sound went to HDMI because `start-emulationstation` forced it there.**
  It wrote `/etc/asound.conf` with `slave.pcm "hw:<vc4-hdmi>,0"` whenever a
  `vc4-hdmi` card existed — and that card comes from
  `CONFIG_SND_SOC_HDMI_CODEC=y`, **not** from `dtparam=audio=on`, so
  removing the latter did not remove it. With `default` pinned to HDMI the
  DAC could never be selected, whatever ALSA saw. It now matches `hifiberr`
  (without the trailing `y`, because the card appears as `sndrpihifiberr` /
  `snd_rpi_simple_soundcard`) and only falls back to HDMI when no DAC is
  present. This is why "no sound on the DAC" and "HDMI works" were both
  true at the same time.
- **Logging was impossible because the daemon lost its output.** The first
  version redirected `>> /var/log/kms2fb.log 2>&1` in the shell - but
  `start-stop-daemon -b` daemonizes with `fork()` and points stdout/stderr at
  `/dev/null`, so the log only ever contained the shell's `echo` line.
  `kms2fb` now opens the log itself (`-l <file>` with `dup2` onto stderr), so
  the log holds what is decided: which plane, which modifier, which source.

- **The diagnosis log was lost twice, for two different reasons.** (1) After
  my init-script edit, `KMS2FB_ARGS` was built before `LOG` was set, so `-l`
  got an empty argument. The daemon exited at once with a getopt error, which
  went to /dev/null under `start-stop-daemon -b`: no daemon, no log, and
  `status` only showed the empty file. (2) Even with the daemon running, the
  log's location kept moving (FAT boot partition, then `/roms`). It is now in
  `/var/log` (a symlink to `/tmp`, tmpfs) on purpose: writing the log shares
  the CPU with copying the picture to the panel, and an SD-card write can
  block - see the tmpfs entry below. Copy it to `/roms/` while it matters.

- **"The plane that moves" was not enough, and the second half of the Kodi bug is
  in the scoring.** Two separate defects, both visible in the log:

  1. `changes` accumulated forever. EmulationStation flips dozens of frames
     before an app starts, so its plane reached ~30 while the new plane's first
     flip scored 1 - the frozen plane won permanently and the daemon copied a
     dead buffer. It is now a *decaying* counter (one point off per idle poll),
     so the answer depends on what moves now, not on what moved earlier.
  2. A plane whose framebuffer cannot be mapped (`handle=0`, i.e. not ours to
     read) still flips, so it outranked a readable plane while producing
     nothing. Such planes are now skipped while any readable candidate exists -
     and if nothing is readable, the log says so instead of pretending.

  Both are covered by `tests/test_kms2fb_planes.c` (`uebergabe`, `unlesbar`,
  `nichts lesbar`).

- **"The log is empty" was my bug, not a manual start.** `S15kms2fb` writes the
  line itself, so an empty file means the log was lost, and it could only be
  lost by the mechanism I had already fixed once and then reintroduced: a
  daemonised process has stderr on `/dev/null`, so *anything written before the
  log file is opened* disappears - including every early diagnostic, which is
  precisely the interesting part. Logging is now automatic (open `/var/log/`
  unless stderr is a terminal, `-l` overrides, line-buffered) and every line
  carries `[+uptime]`, the plane, and the fb id, so a line can be attributed to
  a phase. `S15kms2fb status` prints process, options, last 40 log lines, panel
  and DRM nodes, plus dmesg, in one command.

- **Log spam destroys the information it is meant to carry.** An unmappable
  framebuffer was reported per frame (~100 lines/s), which was 226 of 247 lines
  in a test. Rate-limited to one line per 3 s: 15 of 36.

- **Kodi picks planes by format, not by type - which broke the whole premise of
  the daemon.** `FindPlanes()` in `xbmc/windowing/gbm/drm/DRMUtils.cpp` takes the
  first plane offering NV12 as video plane and the first *other* plane offering
  XRGB8888 as gui plane; on vc4 that can be an overlay plane. The daemon followed
  "the primary plane", which after ES exits belongs to fbcon again - hence HDMI
  showing Kodi while the panel showed old boot text, and two competing planes
  after the exit. It now tracks every plane and follows the one whose framebuffer
  actually changes (`tests/test_kms2fb_planes.c`), because an app flips and the
  console does not.

- **Direct SPI is a deliberate second panel route, not a rewrite.** The panel log
  split the cost: ~70 ms de-tile + ~63 ms scale/write, while the bus alone needs
  ~102 ms - the difference is fbtft (deferred IO, per-pixel `cpu_to_be16`, no
  register access), not bandwidth. `-P direct` writes the SPI0 FIFO from the
  peripheral registers with the two documented BCM2835 tricks (even CDIV, DLEN in
  polled mode), after unbinding spi-bcm2835 and fbtft through sysfs. `/dev/mem`
  is usable here: `CONFIG_DEVMEM=y` and `CONFIG_STRICT_DEVMEM` is off.

- **Old and new EmulationStation frames alternating on the panel is page
  flipping plus a slow copier, not a mixed buffer.** The log shows the same
  plane cycling through fb 670/671/673 - ES renders into several buffers and
  flips - while `kms2fb` samples the front buffer only every ~200 ms, so
  consecutive panel frames come from different generations. fbcon shows one
  kernel-owned framebuffer written in place (`fb=669`, no flip), so it has no
  second generation to mix with. Change detection removes both the lag and
  most of the cost.

- **Rendering the scanout at the panel's 480x320 is not available.** That
  resolution is in neither the CEA nor the DMT list, so `video=HDMI-A-1:480x320`
  would take HDMI - the diagnostics display - down with it, and it would only
  shorten the de-tile, not the ~125 ms panel write. The blit already writes
  exactly 480x320 destination pixels.

- **The scanout was located once, at boot — and that was the Kodi bug.** The
  device log proved it: `cannot read the scanout (plane=84 crtc=0)` exactly at
  the ES→Kodi handover, followed by a long stretch of `de-tile 0.00 ms` at a
  steady 16 fps. `de-tile 0` means the buffer is *linear*, and the only linear
  640x480 buffer in this system is fbcon's — i.e. after Kodi took over, the
  daemon was still reading plane 84, which had been handed back to the console,
  so the panel showed old boot text while HDMI showed Kodi. `source_locate()`
  now runs every 2 s and immediately after a failed read, and `GETPLANE` is
  answered from `plane->state` (drm_plane.c), so it follows modesets.

- **"Mixed" pictures came from a plane choice that was arbitrary.** Several
  primary planes can be valid at once (VC4 has one per crtc; observed live:
  plane 32 on crtc 47 and plane 48). The old loop simply kept the **last**
  match, so re-locating could flip between two candidates and alternate two
  different images on the panel. The choice is now deterministic: the plane on
  the crtc driven by the connected connector, lowest plane id as tie-break.

- **That deterministic rule still chose nothing — the device log (image `.6`,
  `dl/kms2fb.log`) proved it and forced the current design.** Up to `+16.8 s`
  the log shows ES on `plane 84 primary crtc=95 fb=669` at ~50 fps; from
  `+20 s` to the end it shows only `planes (still unreadable), following
  plane=0 crtc=95:` with a single line beneath it:
  `plane 96 other crtc=95 fb=668 bad=0`. So (1) the picture was on **overlay
  96**, the only plane attached to the mirrored CRTC, flipping its double
  buffer 668 ↔ 674; (2) the daemon followed **nothing**, because the primary
  had been detached by Kodi's atomic modeset and the rule accepted only a
  primary plane — `plane_pick()` returned 0 for 100 s, `source_locate()` fell
  into the legacy `drmModeGetCrtc()` fallback with a dead buffer, and a
  perfectly readable plane sat right there. The rule is now, in order: the
  plane Kodi's own selection names *if it is on screen*, else the primary,
  else **anything attached to the mirrored CRTC** (cursor last), and the
  decision is logged with its reason (`scanout moved to plane=96 crtc=95
  (attached plane)`).

- **The plane test was testing a copy, not the daemon.** `tests/test_kms2fb_
  planes.c` carried its own `scanout_pick()` with its own struct; the daemon's
  rule could be rewritten while the test stayed green. The decision now lives
  in `package/kms2fb/src/plane_select.h` (no DRM headers, no I/O) and both the
  daemon and the test compile that file, so a regression in the shipped rule
  fails the build. The test also carries the observed device case verbatim —
  detached primary, one attached overlay — plus the cursor last-resort and the
  "everything unreadable" branch that used to send the daemon blind into the
  legacy fallback.

- **Kodi's rule was copied from source, but it can only be a preference.**
  `FindPlanes()` in `DRMUtils.cpp` picks the first plane offering NV12 and the
  first other offering XRGB8888; on vc4 *every* plane advertises the same
  format list (`vc4_plane_init()` fills `formats[]` from one table for all
  types), so the rule degenerates to the first entry of the kernel's plane
  list — which is not necessarily the plane that is on screen. It is therefore
  clause 1 of the selection and is printed in the log (`kodi rule: gui
  plane=…`) so the next device run can confirm or refute it instead of
  assuming.

- **The 32→16 blit route was completely untested** — and the test suite was
  the reason: every blit case used a 16 bpp source (`s.bpp = 16`), so neither
  the channel order nor `-r` was ever verified for the XRGB8888→RGB565 path
  that ES and Kodi exclusively use. Two tests added: an exactly computed RGB565
  picture, and the requirement that `-r` exchanges the two 5-bit fields in the
  *output*. Writing the test found the real cost of `to_rgb565`: it truncates
  to 5/6 bits before storing, so reds ≥ 0xF8 all collapse to 31 and a "swap
 did not change anything" reading was simply an unlucky gradient.

- **`plane=0` in the log was the real bug, not the tiling.** `source_locate()`
  looks for a plane whose `type` property is `DRM_PLANE_TYPE_PRIMARY`, and
  found none — because without `DRM_CLIENT_CAP_UNIVERSAL_PLANES` the kernel
  filters the primary and cursor planes out of `drmModeGetPlaneResources()`
  entirely (verified live: 2 planes / 0 primary before the call, 6 planes / 2
  primary after, and the call succeeds on an `O_RDONLY` descriptor). So it
  fell back to `drmModeGetCrtc()`, which mirrors only *legacy* state: atomic
  page flips are invisible there. That single omission explains both symptoms
  the panel showed — Kodi rendering nothing at all (Kodi flips atomically) and
  the picture flickering between ES and the emulator when a game starts (two
  clients, one stale mirror).

- **A round-trip test cannot validate a memory layout.** `tile()` and
  `de-tile()` share the address arithmetic, so running one after the other
  returns the original for *any* bijective guess — including a wrong one. That
  is how a broken aligned fast path passed a round-trip and only failed once
  the two paths were compared *against each other*. The tests now do that:
  `PATH` compares the fast path byte for byte against the pixel loop, over
  21 120 boxes, both directions, with `y0` also taking non-utile-aligned values
  so the utile-row wrap is exercised. The pixel loop is the reference because
  it is the code the panel proved.

- **Mesa's two LT helpers do not agree with each other, and copying the
  formula verbatim was wrong.** `vc4_lt_image_aligned()` multiplies the row by
  `gpu_stride` while `vc4_lt_image_unaligned()` runs the same value through
  `swizzle_lt_x()`; `vc4_t_image_helper()` hands both `stile_w * cpp`. The two
  agree only for `cpp == 1`. Worse, `swizzle_lt_x(~0, cpp)` is used as a mask
  in the increment form but is not a mask at all (`0xffffffce`), so a "clean"
  port of the counter walks the wrong addresses for 16 bpp. The fast path
  therefore keeps the unaligned counter verbatim and only replaces the pixel
  loop by one 16-byte `memcpy` per utile row.

- **`utile_stride_bytes()` is the *tiled* line length, not the CPU's.** At
  16 bpp a utile holds eight pixels per row (16 bytes) — so a tiled-side
  constant and a linear-side stride that happen to be equal at 32 bpp (4·4 =
  16) are *not* equal at 16 bpp (8·2 = 16 vs. 16). A copy helper that takes
  one length for both sides is silently correct for exactly one colour depth.
  Measured, not assumed: whole-subtile probing with unique pixel markers.
- **Page flipping would have made `kms2fb` unusable.** `source_refresh()`
  re-reads `fb_id` every frame because a flipping client changes it — and a
  client that flips changes it *twice* per frame. Mapping "the current
  buffer" therefore meant `drmPrimeHandleToFD` + `mmap`/`munmap` on every
  flip **and** a `source …` log line every flip, which would have filled
  `/var/log/kms2fb.log` in seconds. There is now a small LRU cache
  (`MAP_CACHE 4`, empty slots filled first, least-recently-used evicted
  otherwise), and the log line lives where an entry is *created*, so a
  flip between two known buffers costs one map lookup. Found while
  reviewing, not by testing — the host has no flipping client to observe.
- **…and the eviction had a use-after-free.** Dropping the LRU entry
  munmap'd it while the `source` view could still point at it; if the
  replacement `map_fill()` then failed, the `fb_id == s->fb_id && s->map`
  test in `source_refresh()` still looked valid and skipped the retry, so
  the next successful refresh would blit from freed memory. The view is now
  cleared *before* the eviction, which makes the test fail and forces the
  retry.
- **A test that passes against a stale binary proves nothing.** After
  introducing a compile error, `rm -f` was skipped, gcc left the previous
  binary in place, and both `kms2fb -h` and the blit test "passed" against
  the old build. Deleting the outputs before every rebuild is now part of
  the routine — the same trap class as Buildroot keeping a stale file.

- **F1–F4 are swallowed by ES, and a VT switch was never viable anyway.**
  The first attempt at a console was `chvt` on `tty2`. Three things ruled
  it out: `chvt`/`openvt`/`fgconsole` are not in the image at all
  (`BR2_PACKAGE_KBD` is off, and busybox has none of them);
  EmulationStation consumes F1–F4, so `Ctrl+Alt+Fn` does not reach the
  kernel; and grepping SDL2's `src/video/kmsdrm/` for `VTEnter`, `VTLeave`,
  `SIGUSR1`, `KDSETMODE` and `VT_RELDISP` finds **nothing** — the backend
  has no VT handling, so suspending a running ES across a VT switch was
  never something to rely on. The shipped solution avoids all three: a
  `CONSOLE` entry in QUICK ACCESS drops `/tmp/es-console` and calls
  `quitES(QUIT)`; `inittab` respawns `start-emulationstation`, which sees
  the marker and `exec`s a shell on tty1. `/tmp` is tmpfs, so the marker
  cannot survive a reboot, and it is consumed before the shell starts, so
  `exit` always returns to ES. Reaching the shell needed no new package,
  no VT switch and no kernel change.

# Work State

## Completed

- Full repo/branch investigation and architecture analysis.
- Deleted OrangePi board/config from git: board/orangepi-zero2w/ (44 kernel patches, extlinux, genimage, linux.fragment, post-build, rcS, inittab) and configs/orangepi_zero2w_defconfig.
- Removed stale artifacts: buildroot/output/, tmp/, build.log, dl/linux-6.18.60.tar.xz.
- Ported from orangepi_zero2w: package/libfreeimage/, ES patches 0001-add-unistd-include-for-gettid.patch and 0002-fix-wexitstatus-rvalue.patch, mame2003plus patch, updated libretro .mk files.
- Created configs/pi1_es_kodi_defconfig with ARMv6 Bootlin glibc, bcmrpi, Pi1 DTBs, eudev, Mesa VC4/EGL/GLES/GBM, SDL2 KMSDRM/GLES/Mixer, ALSA, Python PY_PYC, Kodi 21.3 GLES/ALSA, ES/RetroArch/cores, 512M rootfs.
- Created board/pi1/{config.txt,cmdline.txt,linux.fragment,genimage.cfg.in,post-build.sh,post-image.sh}.
- Created Pi1 rootfs overlay: etc/inittab, etc/retroarch.cfg, usr/bin/start-emulationstation, usr/bin/batocera-kodi, usr/bin/kodi, restored usr/bin/es-ra, sbin/shutdown, ES configs/theme/splash; scripts executable.
- start-emulationstation waits for DRM/input/ALSA, creates save/screenshot dirs, generates /etc/asound.conf for the dynamic VC4 HDMI card.
- post-build.sh removes /etc/init.d/S50kodi and copies Games/ to /roms; fixed project-root discovery via PI1_PROJECT_DIR/upward search.
- Updated package/emulationstation/Config.in: removed Boost/Eigen, added Mesa3D/VLC, removed unused GIT_VERSION option, fixed URL.
- Updated package/emulationstation/emulationstation.mk: removed boost/eigen/pugixml deps.
- Removed unused package/emulationstation/FindOpenGLES.cmake.
- Rewrote build.sh for Pi1: pi1_es_kodi_defconfig, board/pi1, PI1_PROJECT_DIR, JOBS support, removes stale OrangePi files, cleanly re-syncs board/package dirs, registers custom packages.
- Rewrote README.md and PLAN.md for Pi1.
- Restored pristine buildroot/support/scripts/check-kernel-headers.sh (old bypass hack removed).
- Applied defconfig successfully; verified key symbols: Kodi, Kodi GBM platform, GLES renderer, PY_PYC, Mesa VC4/EGL/GLES/GBM, SDL2 KMSDRM, libgbm/EGL/GLES/udev, ES, VLC, XKEYBOARD_CONFIG, RetroArch RGUI (Ozone off), Gambatte.
- ~~Build started in background (JOBS=3 ./build.sh > build.log 2>&1)~~ — that build never completed and `build.log` is gone; `buildroot/output/` had been copied from a different, meanwhile deleted project (`/home/tux/Dokumente/projects/buildroot-EmulationStation`), leaving 219 host binaries with dead RPATHs (`pkgconf: libpkgconf.so.5 not found`, `autoreconf: Can't locate Autom4te/ChannelDefs.pm`). `buildroot/output/` was deleted and the build restarted from scratch.
- RetroPie-parity pass (see "Decisions added"): minimal defconfig restored, snes9x2002 restored with `ARM_ASM=1`, QuickNES flags trimmed, `video_threaded` + 48 kHz audio, Kodi joystick support, Pi Zero DTBs, faster device waits, no DHCP/no SSH, `build.sh` fixes (stale package cleanup, legacy libfreeimage block, `savedefconfig` target, package-name validation), README/PLAN updated.

- **USB sticks are mounted now (16 Dec).** Kodi mounts nothing itself:
  `CUDevProvider` (`UDevProvider.cpp`) reads `/proc/mounts` and only lists
  devices that are already mounted, so a stick was announced and never showed
  up under "Files". `/usr/sbin/usb-mount` mounts partitions under
  `/media/<label>` on the udev `add` event (vfat with utf8, exFAT through the
  shipped module) and unmounts them on `remove`; it is started by
  `/etc/udev/rules.d/60-usb-mount.rules`.
- **Why fbcp on RetroPie is faster: DispmanX (18 Dec).** `fbcp-ili9341`
  reads a framebuffer the GPU has already composited - panel size, RGB565.
  It never de-tiles, scales or converts; it only diffs and DMAs. Under KMS
  (which ES and Kodi need) there is no DispmanX, so the scanout has to be read
  in software: de-tile (~60 ms, uncached dma-buf reads) is the price of KMS,
  not a detail of our implementation.
- **The audio test shows real ALSA xruns (18 Dec).** `/roms/audio-test.log`
  from the PREEMPT kernel (`6.12.61 #2 PREEMPT`): card 0 is vc4-hdmi, card 1
  the HiFiBerry, `/etc/asound.conf` routes to `hw:1,0` correctly - and a pure
  440 Hz sine produces repeated `ALSA buffer xrun` at 48 kHz and 44.1 kHz,
  playing at 0.84-0.91x realtime. The buffer runs empty even without an
  emulator, so this is the crackle's cause. The script's hw_params sample was
  wrong (it read card0/pcm0p, i.e. HDMI, which reported "closed"); it now scans
  for the PCM that is actually running, so the next log shows rate, period and
  buffer size.
- **Kodi needs libpostproc from ffmpeg40 (20 Dec).** First runtime start
  died on `libpostproc.so.57: cannot open shared object file` - status 127,
  no kodi.log (the loader fails before Kodi's logger exists). ffmpeg40 had
  been built LGPL-only, which silently disables postproc; Kodi's FindFFMPEG
  then found the tree's ffmpeg 6.1 pkg-config and linked 6.1's postproc
  (57), which is not in the image. ffmpeg40 now builds `--enable-gpl`
  (postproc is GPL) and kodi18 gets `-DFFMPEG_LIBPOSTPROC` pinned to
  /opt/ffmpeg40 so the resolution cannot drift back to the tree.
- **Panel default is `-P dma` (18 Dec).** Markers: `/roms/panel-fb` goes back
  to the kernel path, `panel-direct` to the polled loop. A failed direct open
  falls back to `/dev/fb1` instead of exiting, and the stats line gains
  "(dma)" once the DMA really carried frames, so the next log shows whether
  DMA was used at all.
- **Half height mode `-H` (18 Dec).** Uses only every second panel row and
  clears the others once, so an update needs half the bytes (307200 -> 153600,
  ~39 ms at 31.25 MHz). The price is half the vertical resolution - each shown
  row stands for two, and each shown row is the 2:1 box average of the two it
  replaces (`(a & b) + (((a ^ b) & 0xf7de) >> 1)` in RGB565) instead of one of
  them being dropped - and it is the honest version of "interlace without the
  second half": rows that are never written cannot flicker, they just stay
  black. Marker `/roms/panel-half`.
- **SPI clock is tunable at runtime (19 Dec).** `/roms/spi-cdiv` (first
  number in the file, comments allowed) is read by S15fbcp and exported as
  `spi_cdiv`; fbcp's `spi.cpp` was patched to use it for both the register
  write and its pacing calculation.  Shipped default 10 (25 MHz), with the
  measured values in the file's comment.  `S12cpu-perf` also sets the CPU
  governor to `performance` (the default `ondemand` costs wakeup latency for
  audio and emulation; the SPI clock is independent of it).
- **Half-mode alternation must not drive the diff (20 Dec).** The first
  `panel-half` variant alternating which row of a pair is shown on every
  frame; but fbcp diffs *consecutive snapshots*, so with the alternation in
  the loop every pair's shown row changed every frame - a static picture
  refreshed (and flickered) as a whole, confirmed by the user three times.
  The mix is now event-driven: per row pair the patch keeps a private copy
  of the previous snapshot and which of the two rows is currently displayed.
  If the displayed row changed, fbcp refreshes - and takes the *other* row
  (the one due in the alternation cycle); if nothing changed it re-sends the
  displayed row's unchanged content, so the diff produces zero traffic.
  Static picture: no flicker at all. Moving picture: the affected pairs
  alternate every refresh, which is the optical mix. Verified with a host
  simulation of fbcp's diff (static pair: 0 rows/frame; moving pair: exactly
  1 shown row/frame, alternating A/B).
- **fbcp's chained DMA is timing-critical on the Pi 1 (19 Dec).** A full
  frame is 307200 bytes and fbcp chains 5 DMA chunks of 65504 (DLEN is 16
  bits). At 31.25 MHz only the first chunk arrived - about a quarter of the
  panel, the rest dark. At 15.6 MHz the whole picture was correct, so the
  chain works but needs slack on this slow single core (the chain CBs program
  DMA registers from inside a DMA channel). Now running at 20.8 MHz with the
  diffing back on; if it truncates again, the chain has to be replaced by
  simple sequential chunks.
- **Interlace removed again (18 Dec).** It sent only one half per update
  (alternating, and the half with pending changes), but the panel always held
  one half of the newest frame next to one half of an older one - combing that
  cannot be avoided.  `-H` (half height) is the honest version and replaced
  it: one half is used for good, the rest is cleared once.
- **Kernel rebuilt for audio latency (18 Dec).** `CONFIG_PREEMPT=y` and
  `CONFIG_HZ_250=y` in `linux.fragment` instead of the bcmrpi default
  (`PREEMPT_VOLUNTARY`, `HZ=100`), and RetroArch's `audio_latency` goes from 64
  to 128 ms.  The audio thread must be woken in time to refill the ALSA buffer;
  the default could leave it waiting for a tick plus kernel work.
- **Logs on tmpfs, less output (18 Dec).** `/var/log` is a symlink to `/tmp`
  (tmpfs); writing there cannot block on the SD card - the daemon shares the
  CPU with copying to the panel, and an SD write would be the worst kind of
  interruption. kms2fb logs to `/var/log/kms2fb.log`, usb-mount to
  `/var/log/usb-mount.log`; copy them to `/roms/` if they are needed later.
  The statistics line now appears every 10 s, the periodic plane dump every
  30 s (the plane questions are answered, this is only a trail). Outage dumps
  stay at 5 s.
- **Interlace option (17 Dec, removed 18 Dec).** `-i` looked at every other
  row per update, alternating even/odd. On an LCD with GRAM a half picture is
  complete, but the bus time for a full picture stays the same and the panel
  mixes two frames - it was replaced by `-H`.
- **DMA backend for the panel (17 Dec).** The polled FIFO loop cost the whole
  CPU (~300 ms per full frame). `-P dma` (`/roms/panel-dma`) now exists: a TX
  control block (DMA channel 7, permap 6, `DEST_DREQ`, `SRC_INC`,
  `WAIT_RESP`) copies from uncached mailbox memory into the SPI FIFO, and a
  second block (channel 1, permap 7, `DEST_IGNORE`) drains the RX FIFO -
  without it the TX channel stalls. Channels 1 and 7 cannot be used by the
  kernel according to `brcm,dma-channel-mask = <0x7f35>` in
  `bcm2835-common.dtsi`, so they cannot collide with audio or SD. The memory
  comes from `/dev/vcio` (MEM_ALLOC uncached+coherent, MEM_LOCK) and is mapped
  through `/dev/mem`; without DMA the polled path stays as fallback. In
  addition the polled loop yields the CPU every 256 bytes (`sched_yield()`).
- **Only changed rows go to the panel (17 Dec).** `blit()` always draws into a
  private frame; `present()` compares it row by row with a shadow of the panel
  content and sends only changed, contiguous rows (one CASET/PASET window per
  range) to `/dev/fb1` or over SPI. Before, every frame went into fb1 in full,
  which marked all pages dirty and made fbtft resend the whole display even
  when a menu entry had moved.
- **SPI clock 24 -> 32 MHz (17 Dec).** `dtoverlay=piscreen,speed=32000000` in
  `config.txt` (FAT partition, editable from a PC if needed): 307200 bytes take
  ~102 ms at 24 MHz (9.8 fps) and ~78 ms at 31.25 MHz (12.8 fps).
  fbcp-ili9341 reports 28-32 MHz as working for this display
  (`dl/ili/waveshare35b.h`).
- **Direct panel path: unbinding spi-bcm2835 switches the SPI clock off
  (17 Dec).** `bcm2835_spi_remove()` calls `clk_disable_unprepare()` and
  releases the pinctrl state - after unbinding, the controller is no longer
  usable from the registers (transfers "complete", but nothing reaches the
  panel). Raw mode (nothing unbound) worked, which fits. Only
  `fbtft`/`ili9486` are unbound now, the SPI controller stays bound and
  clocked; and unbinding happens before the pins are muxed (previously the
  release reset them).
- **Direct panel path: parameters must be 16-bit words (17 Dec).** The raw
  test proved the data path (red picture visible), so the init was to blame.
  fbtft runs with `regwidth=16` (overlay), so `fbtft_write_reg16_bus8()`
  (fbtft-bus.c) writes **the command and every parameter** as `__be16`, i.e.
  with a leading `0x00`: CASET receives eight bytes
  `00 00 00 00 00 01 00 DF`. Our 8-bit parameters shifted the address window,
  and all pixel data landed outside it. `panel_cmd()` sends 16-bit words now
  as well; the pixel data stay two bytes per pixel
  (`fbtft_write_vmem16_bus8`).
- **Direct panel path: GPIO is fine, data does not arrive (17 Dec).** The
  read-back check in the log shows `dc pin 24 reads back 0/1` - the DC line
  really switches. The ID read still returns `00 00 00 00` and the red self
  test is invisible; since the ID would also be empty with MISO
  disconnected, that alone proves nothing. Hence `-P raw`
  (`/roms/panel-raw`): the kernel drivers stay bound and the working fbtft
  initialization stays in place, only the pixel data goes through the
  registers. Red visible = data path fine, init sequence to blame; no red =
  data path broken. Additionally MADCTL 0xE8 (what `set_var()` really sets for
  rotate 270 + bgr) instead of 0x28.
- **USB: busybox blkid reports no filesystem type at all (16 Dec).** First the
  whole blkid line had been taken as the type (`mount -t /dev/sda1: LABEL=...`
  -> "No such device"); then the new log showed
  `/dev/sda1: LABEL="ext4-transfer" UUID="..."` without any TYPE - the TYPE
  output is a busybox build option and is off in this image. The fallback loop
  over vfat/exfat/ntfs3/ext4 only ran when a type was reported, so it was
  never reached with an empty type. Now an empty type goes straight to trying
  them all (the kernel checks the superblock magic, a wrong type cannot mount
  anything).
- **Direct SPI path: DLEN while a transfer is active (16 Dec).**
  `panel_write()` left `CS_TA` set, but DLEN is only writable with TA=0
  (`spi-bcm2835.c` resets TA after every transfer) - every block after the
  first would have been transferred with the first block's length. TA is now
  cleared at the end of a block, and after init a red self test is written:
  red = data path ok, white = data path dead (DC, clock, FIFO, pin mux).
- **Audio crackle: the copier's priority (16 Dec).** The panel transfer is a
  busy-wait over SPI (~100 ms per frame at 20.8 MHz) and competed at normal
  priority with the emulator and its audio thread for the single CPU. kms2fb
  now sets `nice(19)`: the program whose picture is copied, and its audio
  output, always win; the panel is updated in what is left. That fixes the
  cause (CPU contention), not the bus time itself - the real fix for both is
  DMA for the SPI transfer (implemented later, see above).
- **Direct SPI path: DC was not DC (16 Dec).** The white picture when testing
  `/roms/panel-direct` had a code cause: `panel_write()` signalled "pixel
  data" through `CS_CSPOL` (chip-select polarity), while the ILI9486's D/CX
  line is GPIO24 according to the overlay and was only set low once at init.
  So every pixel byte was interpreted as a command. GPIO24 is now switched per
  block, the backlight (GPIO22) is switched on explicitly, and the init
  sequence is exactly the overlay's (order, C5 parameters, 255 ms wait after
  the first sleep-out).
- **CPU load limited and direct panel init made safe (16 Dec).** `-F fps`
  (default 20) limits how many frames per second are copied - the loop is
  paced at 60 Hz by `wait_next_frame`, so without a limit every frame was
  de-tiled, blitted and pushed over SPI, and exactly that CPU was missing for
  the emulator on the single core. Skipped frames also skip sampling and the
  dma-buf cache sync. In addition `panel_direct_open()` only unbinds the
  kernel drivers after `/dev/mem` and the registers are mapped: before, a
  later error could kill `/dev/fb1` while the message said "keeping
  /dev/fb1" (a fallback that cannot fall back). `/roms/panel-direct`
  switches the direct SPI path on without a rebuild.


- **Stale pictures explained and fixed (16. Dez): the map cache trusted
  recycled framebuffer ids.** The device log of the ES→Kodi→ES→Gameboy run
  shows Kodi presenting on fb 670 - the id ES used minutes earlier - without a
  `source` line, i.e. served from the cache. The kernel allocates fb ids with
  `idr_alloc`, which reuses the lowest free number, so a freed buffer's id
  comes back for the next client while our mmap of the old buffer stays valid.
  Result: ES images during Kodi, Kodi images in ES, and a three-way flicker in
  the emulator. Fix: cache entries expire after 2 s without being on screen
  (`MAP_CACHE_TTL_MS`) and a plane change flushes the cache.
- **De-tile optimized (16. Dez)**: the inner loop advanced the utile address
  by running the swizzle counter `uw` times per 16-byte copy; consecutive
  utiles are exactly 64 bytes apart, so it now steps `+64`. Host benchmark
  (the shipped code compiled in, 640x480 at 32 bpp): 0.44 -> 0.17 ms/frame
  (2.4x). The de-tile also runs only when the frame is actually copied -
  change detection reads the tiled buffer directly - and the sample buffer is
  reset when the framebuffer changes, so a new buffer is never judged
  "unchanged" against the previous one's samples.
- **Plane order changed: primary first.** After Kodi exits, its overlay can
  stay attached with a frozen framebuffer; preferring it kept the last Kodi
  picture on the panel while ES already drew on the primary. Kodi is still
  covered because it detaches the primary (proven in `dl/kms2fb.log`), so the
  Kodi plane is the second clause, not the only one.
- **Build run 8 finished with `BUILD EXIT=0`** (14. Dez 21:06), version
  `2026-12-14.7 (follow the plane that is on screen: kodi gui, primary, any
  attached)`; both unit tests `ALL OK` (the planes test now compiles
  `package/kms2fb/src/plane_select.h`, i.e. the shipped rule).
- **Earlier build run 7 finished with `BUILD EXIT=0`** (11. Dez 20:58) and
  `sdcard.img` (604 MB) was regenerated.
- **Static validation of the final image — everything present:**
  - cores: `gambatte`, `quicknes`, `snes9x2002`, **`frodo`** in
    `/usr/lib/libretro/` (frodo is `ELF 32-bit ARM EABI5`)
  - `es_systems.cfg`: gb/gbc→gambatte, nes→quicknes, snes→snes9x2002,
    **c64→frodo**; theme logo `themes/pi1/c64/logo.png` present
  - `/roms/{c64,gb,gbc,megadrive,nes,snes}` — note `Games/megadrive/`
    holds a `.gen` the user added, but ES has no mega-drive system entry
    (core removed in b33213f), so it is copied yet never shown
  - Kodi: `kodi.bin`, `batocera-kodi` (no `KODI_HOME` export,
    `MALLOC_MMAP_THRESHOLD_`, `KODI_DEBUG="--debug"`, `core_pattern`),
    `br-kodi`, `es-input-to-kodi.py`, `peripheral.joystick.so`,
    **no `S50kodi`**
  - `es-input-to-kodi.py` writes to
    `userdata/addon_data/peripheral.joystick/resources/buttonmaps/`
  - network: `/etc/network/interfaces` has only `lo`, no dropbear files,
    no `S50dropbear`
  - `retroarch.cfg`: `video_threaded=true`, `audio_out_rate=48000`,
    `menu_driver=rgui`
  - six DTBs incl. `bcm2708-rpi-zero(-w).dtb`

## Active

- **Image `2026-12-18.1` is built** (`BUILD EXIT=0`, 18 Dec, both unit tests
  `ALL OK`): DMA panel backend, tmpfs logging, reduced log volume.
- **Waiting for device feedback** on `/roms/panel-dma` (does the DMA line
  appear, is the emulator smoother, is the crackle gone?), on
  `/roms/panel-half` and on the audio evidence (`hw_params`, `status`,
  XRUNs).
- **Kodi hardware decoding is an open design question** (see "Decisions"): the
  Pi's H.264 decoder exists in the kernel but Kodi 21 has no V4L2 M2M frontend.
  A device benchmark with `ffmpeg` decides whether patching Kodi is worth it;
  the first attempt hung in the console and has not been evaluated.
- **Runtime validation on the Pi 1** is still open for the non-panel parts:
  boot time without a cable, ES fluidity, NES/SNES/C64 speed including sound,
  Kodi start -> exit -> ES, shutdown/reboot exit codes, the 256-MB guard and
  the gamepad in Kodi.

## Blocked

- **Emulator picture stutters and audio crackles while the picture moves.**
  The panel is bus-bound (~78 ms per full frame at 31.25 MHz, 12.8 fps at
  best) while the emulator draws 60 fps. DMA and `nice(19)` address the CPU
  side, not the bus. Not measured on hardware yet.
- **`-P dma` and `-i` have never run on hardware.**
- **Kodi video playback**: HD H.264 cannot be decoded in real time on ARMv6
  without the (unused) hardware decoder; the OGV exit (1920x1072 Theora,
  no swap) is unexplained until `kodi.log` / `core` is available.
- Panel refresh is still judged insufficient by the user; the remaining cost
  is the SPI bus itself.

# In progress: legacy display stack (Kodi 18 + DispmanX)

Started 18 Dec - **legacy is the new default** (decision of the user: with
KMS the sound, the emulator frame rate and Kodi's video playback are not
acceptable).  The old stack is the only one with DispmanX, which the panel
driver (fbcp-ili9341), Kodi's Raspberry Pi decoder and the GPU-composited
copy need.

Why it is needed: Kodi 21 has no V4L2 M2M frontend, ffmpeg 6.1's v4l2m2m does
not output DRM PRIME frames, and Kodi's DRM path accepts only DRM_PRIME or
planar YUV - so the Pi's H.264 decoder cannot be reached.  DispmanX also
hands fbcp an already composited RGB565 buffer at panel size, which is why it
never needs to de-tile or scale.

What it touches (this is a stack change, not a version bump):
- kernel/config.txt: legacy firmware display instead of `vc4-kms-v3d`
  (`bcm2708_fb`, `gpio=22=op,dh` for the panel backlight, no `piscreen`)
- SDL2: `--enable-video-rpi` with `vc-userland`
- EmulationStation, RetroArch and (later) Kodi: GLES/EGL from userland
  instead of Mesa
- panel: `fbcp-ili9341` instead of `kms2fb`

Build discipline (20 Dec, user feedback after build 112 took >1h24m):
- No full clean and no `rm -rf` of whole build dirs for existing packages.
  Buildroot's selective targets do the job incrementally:
  `./build.sh rebuild <pkg>` (build+install) and
  `./build.sh reconfigure <pkg>` (configure+build+install) re-use existing
  objects; removing only the later `.stamp_*` files is the manual fallback.
- Kodi 18's full recompile (43 min) was unnecessary: the changed
  `-DFFMPEG_LIBPOSTPROC` only needed a reconfigure, which would have kept the
  1264 object files.  Removing Mesa/libdrm/kms2fb (removed packages) did need
  their build dirs plus target/staging file-list cleanup, and the kernel
  rebuild after the fragment change is unavoidable (Kbuild rebuilds broadly
  when `auto.conf` changes) - batch kernel changes and announce the cost.
- Recorded in `AGENTS.md`; `build.sh` gets the `rebuild`/`reconfigure`
  subcommands and a guard on `clean` (which now requires `clean --yes`).
- `build.sh` is never edited while a build is running (bash reads by offset).

KMS stack removed (20 Dec, after KMS was replaced as default):
- deleted `package/kms2fb/`, `board/pi1/rootfs-overlay/etc/init.d/S15kms2fb`,
  `tests/test_kms2fb_blit.c` and `tests/test_kms2fb_planes.c`; removed the
  kms2fb packing and unit-test block from `build.sh`.
- defconfig: no Mesa, libdrm, GBM, SDL2_KMSDRM or kms2fb.  `vc-userland`
  now provides the Buildroot virtual packages `libegl`/`libgles` (replacing
  Mesa), so `SDL2_OPENGLES` stays enabled; `emulationstation/Config.in` no
  longer selects Mesa; RetroArch gets `--disable-kms`.
- kernel fragment: DRM/KMS, CMA/DMA_CMA and the V4L2 M2M codec driver are
  disabled; the firmware framebuffer console (bcm2708_fb) and VCHIQ/MMAL
  (needed by Kodi 18's userland decoder) stay enabled.
- overlay: `audio-test` stops `S15fbcp` in phase 2 instead of `S15kms2fb`;
  `start-emulationstation` no longer waits 5 s for `/dev/dri/card0`; comments
  and README/PLAN updated.  Stale Mesa/libdrm/kms2fb target/staging files are
  cleaned from the incremental build output.

Device logs 20 Dec (build 112) -> fixes:
- **Kodi 18 has no built-in joystick support:** the joystick drivers and
  button-map storage live in the binary addon `peripheral.joystick`, which was
  missing from the target (Kodi 21 bundled it).  Added a shadow package
  `package/kodi-peripheral-joystick` pinned to tag `1.4.9-Leia` (deps kodi18,
  tinyxml, udev; `-include cstdint` via `CONF_ENV` because KodiConfig.cmake
  rebuilds CMAKE_CXX_FLAGS from `$ENV{CXXFLAGS}`).  Kodi's KodiConfig.cmake
  must be selected explicitly (`-DKodi_DIR=.../usr/share/kodi/cmake` +
  `-DCMAKE_MODULE_PATH` + `-DKODI_INCLUDE_DIR`) because a stale Kodi 21
  `KodiConfig.cmake` in staging `/usr/lib/kodi/cmake` gave the addon a 21.3
  SONAME.  Target now has `peripheral.joystick.so.1.4.9` (+ 18.9 SONAME).
- **Kodi log missing:** Kodi writes `/root/.kodi/temp/kodi.log` and the wrapper
  only copied it after an orderly exit; when Kodi could not be exited and the
  board was powered off, the copy never happened.  `batocera-kodi` now mirrors
  the log to `/roms/kodi.log` every 2 s while Kodi runs (size-change check,
  atomic rename, final copy after exit), writes a timestamped marker into
  `/roms/kodi.out.log` at start, runs `es-input-to-kodi.py` with `python3 -u`,
  and the `kodi-first` path also goes through `batocera-kodi`.
- **Kodi only on HDMI, not on panel:** Kodi 18's `RPIUtils.cpp` calls
  `vc_tv_hdmi_power_on_explicit_new()` on every `SetNativeResolution`, even
  when the firmware is already in that HDMI mode.  That mode set triggers the
  known DispmanX snapshot failure; fbcp-ili9341 exits on the first failed
  `vc_dispmanx_snapshot()` and the SPI panel freezes while Kodi shows on HDMI.
  `KODI18_KEEP_HDMI_MODE` pre-configure hook skips the HDMI mode set when
  current TV state already matches requested group/mode and no stereo mode is
  active; incremental `kodi18-reconfigure` only rebuilt RPIUtils + linked.
- **Fragments on black rows in half mode:** the half-mode `hhPrev` buffer was
  allocated as `gpuFrameHeight * gpuFrameWidth*2` (width*height) but indexed
  with the real scanline stride (`gpuFramebufferScanlineStrideBytes >> 1`),
  so every frame wrote ~3 KB past the allocation into adjacent heap memory.
  Allocation now uses `gpuFramebufferSizeBytes`.  Also disabled fbcp's own
  interlacing when `panel_half` is set (it skipped visible rows on alternate
  passes and interacted badly with the row alternation), and made fbcp stdout
  line-buffered so `/roms/fbcp.log` is complete live (snapshot failures and
  statistics were hidden in a 1 KB stdio buffer at power-off).

Pieces done so far:
- `vc-userland` package (renamed from the removed `rpi-userland`, see below),
  installs to `/opt/vc`, builds with GCC 14 / CMake 4.
- `fbcp-ili9341` package (Waveshare 3.5" B/ILI9486, ARMv6, DMA, DC=24,
  reset=25, SPI divisor 8).  `SINGLE_CORE_BOARD` is OFF because it enables
  ARMv6 asm that GCC 14 rejects; it links `-lvchostif`.
- SDL2 shadow package with the RPI video driver enabled.
- ES links userland GLES; RA is built with `videocore`/`dispmanx` and without
  modeline (an upstream inconsistency: with `HAVE_VIDEOCORE`,
  `video_crt_switch.c` drops a function that `video_driver.c` still uses).
- `S15fbcp` is now the default panel driver (`/roms/panel-off` disables it);
  `S15kms2fb` runs only with `/roms/panel-kms2fb`.
- `S16dispmanx-test` logs on every boot to `/roms/dispmanx-test.log`
  (model, cmdline, DRM devices, DispmanX display ids 0-4 with their size).

- **`/roms` writable by uid 1000/gid 100, FAT boot partition on `/boot`
  (build 122):** new `board/pi1/post-fakeroot.sh`, registered as
  `BR2_ROOTFS_POST_FAKEROOT_SCRIPT`, runs inside Buildroot's fakeroot pass
  after the blanket `chown -R 0:0` and before `mkfs.ext4 -d`, and sets
  `/roms` to `1000:100` (directories `2775` setgid, files `0664`).  The
  scripts that write logs into `/roms` (`start-emulationstation`, `S15fbcp`,
  `S16dispmanx-test`, `batocera-kodi`, `audio-test`) use `umask 0002`, so
  runtime logs become `0664 root:100` and inherit group 100 from the setgid
  directory.  A new overlay `/etc/fstab` mounts the FAT boot partition at
  `/boot` (`/dev/mmcblk0p1`, `uid=1000,gid=100,umask=000` for synthetic FAT
  permissions); the mount point itself is created in `post-build.sh` because
  an overlay cannot ship an empty directory.  `mount -a` runs before udev in
  inittab, which is safe because `CONFIG_DEVTMPFS_MOUNT=y` makes the kernel
  mount devtmpfs (and thus create `mmcblk0p1`) before init starts.
- **Overclock for clean HiFiBerry audio, SPI panel kept stable:**
  `config.txt` now carries `over_voltage=2`, `arm_freq=900`, `core_freq=500`
  (measured: at stock 700 MHz the ALSA refill thread misses deadlines, at
  900 MHz + two voltage steps the DAC runs clean).  Findings from
  `/roms/fbcp.log` on hardware:
  1. Clock id `0x4` really is `CORE` (`vcmailbox.7`, "Unique clock ids"), and
     with `core_freq=500` alone the firmware reported **current=250 / max=500**
     — the core never actually ran at 500.  `core_freq_min=500` (pin it) was
     therefore added — **and made the board not boot at all**; 500 MHz on the
     core needs far more than `over_voltage=2`.  It is documented as forbidden
     in `config.txt` until the voltage is raised and tested step by step.
  2. `core_freq` is dangerous for the panel because the BCM2835 SPI0 clock is
     `core/cdiv`. `FBCP_ILI9341_RUNTIME_SPI_CLOCK` scales `/roms/spi-cdiv`
     (`file × core / 250 MHz`, no-op at 250 MHz), so the panel keeps its Hz;
     shipped `spi-cdiv` went `10` → `12` because 12 is what the hardware was
     actually running at.
  3. `InitILI9486()` ended with `spi->clk = SPI_BUS_CLOCK_DIVISOR`, which
     **overwrote the runtime divisor** after `InitSPI()` had set it — the file
     only ever reached the log and the DMA pacing, never the hardware. The
     runtime value is now re-applied right after the display init.
  4. **The choppy picture was neither of those**: `spiUsecsPerByte` divided by
     `maxBcmCoreTurboSpeed` (500) instead of the current clock (250), so every
     timing estimate was 2× too fast and fbcp pushed frames faster than the
     bus could drain them (queue overflow → torn picture). It now uses
     `spiCoreHz`; verified numerically as 0.384 µs/byte in all three clock
     combinations. At `max == current` this is a no-op, which is why the
     250 MHz log looked fine.
- **Video playback aborts in Kodi = USB command timeout, not Kodi:**
  `/roms/kodi.log` shows `partial file` from ffmpeg followed by
  `eof reading from demuxer` after 8-10 s, and Kodi ends playback cleanly (no
  crash, no signal).  The decisive pattern: `UDev: Added <mountpoint>` fires
  **5597 ms / 5600 ms** after the *first* read error in two different videos -
  i.e. the USB command timeout (~5 s) plus bus reset and re-enumeration.  So
  the stick stops answering under sustained read load; ffmpeg's avio then
  poisons itself (`eof_reached`) and playback can never recover.
  `core_freq=500` was removed from `config.txt` (it never raised the running
  clock anyway - current stayed 250 while max reported 500 - and every mA
  counts).  Diagnostics: `usb-mount` logs to `/var/log/usb-mount.log` and
  appends a `dmesg | tail -40` on every `remove` (paths moved to `/var/log`,
  see the entry below).  The shutdown hook that used to write `dmesg.log` was
  dropped with that move: /var/log is tmpfs, so a file written at shutdown
  would die with the RAM anyway.  Also fixed: `usb-mount` mangled the volume label
  (`echo`'s trailing newline became a `_`, hence `/media/ext4-transfer_`) -
  `printf '%s'` instead of `echo`.
- **Video abort in Kodi split into two independent bugs (22 Dec logs):**
  1. *Storage*: `dmesg.log`/`usb-mount.log` show the SanDisk Cruzer Blade
     (0781:5567) on `usb 1-1.5` **electrically disconnecting four times in
     16 s** (device 5→6→7→8; `usb 1-1.5: USB disconnect` without any preceding
     `reset ... using dwc_otg`, i.e. the device/port dropped, the host did not
     reset it). Preceded by `WARN::dwc_otg_hcd_urb_dequeue:639: Timed out
     waiting for FSM NP transfer to complete`. Result: `I/O error`,
     `Aborting journal on device sda1-8`, Kodi `eof reading from demuxer` at
     509 s, `GetDirectory - Error getting /media/.../all/`, recovery only at
     520.58 s (`EXT4-fs: recovery complete`). The WARN lives in the
     `dwc_qh_is_non_per` branch guarded by `fiq_fsm_enable && fsm !=
     FIQ_PASSTHROUGH`, i.e. it can only come from a **split** channel - a
     full-speed device behind a high-speed hub, which is the *Adafruit
     dongle* (`1-1.3: new full-speed`), not the high-speed SanDisk. So the
     WARN and the disconnect are probably unrelated; known-issue reference is
     raspberrypi/firmware#1804. Test order (no rebuild needed, `/boot` is
     mounted): different stick/port first, then `dwc_otg.fiq_fsm_mask=0x0E`,
     then `dwc_otg.fiq_enable=0 dwc_otg.fiq_fsm_enable=0`.
  2. *Kodi SIGSEGV* - **root cause confirmed in the core dump** (`dl/core`,
     cross-gdb against `target/usr/lib/kodi/kodi-rbpi`):

     ```
     #0  CVideoBuffer::Acquire()                 r4 = 0, r0 = this+8 = 8
     #1  MMAL::CMMALRenderer::AddVideoPicture()
     #2  CRenderManager::AddVideoPicture()
     #3  CVideoPlayerVideo::OutputPicture()
     ```

     The faulting instruction is `ldrex r3,[r0]` immediately after
     `add r0,r0,#8`, so `Acquire()` ran with `this == NULL`.  Frame #1 shows
     how: `bl __dynamic_cast` -> `mov r4,r0` -> `bl CVideoBuffer::Acquire`,
     i.e. `dynamic_cast<CMMALBuffer*>(pic.videoBuffer)` returned NULL.

     Chain: `out.ogv` is **1920x1072 Theora @15fps, 9 Mbps**, VideoCore
     rejects it (`Failed to commit format ... (THEO) EINVAL`), Kodi falls back
     to FFmpeg, and those frames are plain `CVideoBufferFFmpeg` - the config
     log agrees (`CMMALRenderer::Configure - 1920x1072 ... format:0` =
     `AV_PIX_FMT_YUV420P`).  `AddVideoPicture()` only does `assert(buffer)`
     (compiled out) before dereferencing the cast result.  The
     `mmal_vc_port_info_set ... (2:0): EINVAL` on stderr is that same THEO
     rejection, already present in kodi.log - not a second fault.

     No other renderer could take over: `CWinSystemRpiGLESContext::
     InitWindowSystem()` calls `CRendererFactory::ClearRenderer()` and
     registers **only** `CMMALRenderer`, and upstream's CMake builds
     `LinuxRendererGLES` (the "default" software renderer) for
     android/ios/aml/gbm/wayland but **not** for rbpi.  OMXPlayer is no way
     out either: `OMXPlayerUnsuitable()` rejects a non-`PI:*` audio device
     (our HiFiBerry ALSA one), `COMXAudio` can only output through the GPU
     (HDMI/analogue, never I2S) and would even leave `m_output` uninitialised
     behind its `assert(0)` - so hardware Theora decode and the HiFiBerry are
     mutually exclusive here.

     Fix: `package/kodi18/mmal-software-renderer.sh`, driven by a
     `KODI18_PRE_CONFIGURE_HOOKS` entry (idempotent, fails loudly).  It
     (1) builds `LinuxRendererGLES` + `FrameBufferObject` and the GLES video
     shaders for rbpi - the platform list in both CMakeLists becomes a plain
     `OPENGLES_FOUND`, (2) registers it as the "default" renderer next to
     MMAL, (3) makes `CMMALRenderer::Create()` decline non-MMAL buffers so
     `CRenderManager::CreateRenderer()` falls through to it, and (4) adds a
     NULL guard in `AddVideoPicture()` as a safety net.  H.264 keeps going
     through MMAL unchanged; only software frames (Theora, VP9, ...) take the
     GLES path.  `IsGuiLayer()` is `true` for the GLES renderer, which keeps
     the DispmanX GUI element visible (`PresentRenderImpl` -> `SetVisible`),
     so the frame is actually composited - unlike MMAL, which draws on its own
     overlay.  Expectation: a Pi 1 has no NEON, so 1920x1072 Theora in
     software will be slow, but it plays instead of crashing Kodi.
  Also hardened `usb-mount`: skip whole-disk probing when `/dev/sdX1` exists
  (it only produced failed mounts and an ntfs3 read at the far end of the
  31 GB device) and probe `ext4` first in the fallback list.
- **Panel/Strom/Sound nach dem Vergleich mit einem RetroPie-Image (23 Dec):**
  Auf der Karte lag ein RetroPie-Image mit ebenso 3,5"-ILI9486 und
  HiFiBerry, das schneller refresht, nie knackt und schon bei 4,2 V läuft.
  Befund: dort startet `fbcp-ili9341` aus `/etc/rc.local` (kein Cron, die
  systemd-Unit im Quellordner ist nicht aktiviert), gebaut mit
  `SINGLE_CORE_BOARD=1` und `SPI_BUS_CLOCK_DIVISOR=16` - also **15,6 MHz**,
  nicht 31 MHz (Divisor 8 wäre 31,25). Schneller ist es trotzdem, weil
  `SINGLE_CORE_BOARD` `USE_GPU_VSYNC`, `ALL_TASKS_SHOULD_DMA`,
  `NO_INTERLACING` und `UPDATE_FRAMES_IN_SINGLE_RECTANGULAR_DIFF` einschaltet
  und die DMA-Chunks in Hardware verkettet sind - unser Build hatte all das
  aus (GCC 14 kann die ARMv6-asm nicht), dazu sequentielles DMA,
  `panel-half`-Kopien pro Frame und den 500-ms-Scrub.
  Umgesetzt:
  * `SINGLE_CORE_BOARD=ON`. Die asm in `diff.cpp` wird per `#if 0` ersetzt
    durch `package/fbcp-ili9341/coarse-diff-c.h` (gleiche Semantik,
    bounds-safe; Hook `FBCP_ILI9341_COARSE_DIFF_IN_C`).
  * `panel-half` komplett entfernt (Hook, `S15fbcp`-Export, Marker-Datei,
    Doku) - es war nur ein Fragment-Workaround und halbierte das Bild.
  * Scrub jetzt opt-in über `/roms/panel-scrub` (Arbeit in
    `package/fbcp-ili9341/panel-scrub.h`, Aufruf vor der Diff-Auswahl, damit
    er mit beiden Diff-Strategien läuft).
  * Sequentielles DMA entfernt: die Hardware-Chain ist wieder aktiv. Sie war
    wegen Fragmenten in den schwarzen Zeilen von `panel-half` eingeführt
    worden - dieser Grund ist weg.
  * Strom: `over_voltage=2` entfernt, `arm_freq=800` (statt 900),
    `S12cpu-perf` setzt `ondemand` statt `performance`. Das war die Ursache
    für den Bedarf an einer steifen 5-V-Versorgung (RetroPie läuft dort mit
    Kernel-Default `powersave`, 800 MHz und ohne Overvoltage).
  * Sound: `audio_driver = "alsathread"` in `retroarch.cfg` (ALSA bekommt
    einen eigenen Thread mit Ringpuffer), `video_smooth = "false"` und
    `video_scale_integer = "true"` (kein bilineares Filtern, ganzzahlige
    Skalierung - spart CPU und sieht auf dem Panel besser aus).
  * HDMI-Audio bleibt vorerst unverändert: ob der `snd_bcm2835`-Teil im
    Normalbetrieb wirklich nötig ist, lässt sich nur auf der Hardware
    entscheiden (die EDID-Policy ist ein bestätigtes Feature).
  * Skalierte Breite auf ein Vielfaches von 16 aufgerundet (432 statt 427):
    `/var/log/fbcp.log` zeigte "Performance warning: using slow
    memcpy_to_dma_and_prev_framebuffer_in_c()". Beides hängt an derselben
    Bedingung: die DMA-Kopie verlangt 16-Pixel-Taskbreiten, und der
    Framebuffer-Stride (`RoundUpToMultipleOf(width*2, 32)`) ist nur bei
    16-aligned Breite gleich `width*2` - und genau das prüft
    `framebufferSizeCompatibleWithCoarseDiff`. Bei 427 war der Stride 864
    statt 854, also lief der Single-Rect-Diff gar nicht, sondern der
    langsame Zeilen-Fallback.
  * Offen: `/tmp/fbcp-restart.log` (Absturz beim Emulator-Start liegt nicht
    in /var/log) und die USB-Fehlerflut des Logitech-Empfängers (full-speed,
    error -32 = EPIPE, dwc_otg-Split-Pfad).
  * Erst-Boot-Erweiterung der SD-Karte: `package/expand-rootfs/` (C-Helfer,
    schreibt den MBR-Eintrag um und meldet die neue Größe per
    `BLKPG_RESIZE_PARTITION` an den laufenden Kernel) plus
    `S13expand-rootfs`, das danach `resize2fs` online auf dem gemounteten
    ext4 ausführt - kein Reboot, kein Unmount, idempotent (zweiter Lauf:
    "already spans the device").  Bei GPT oder wenn ein Fehler auftritt,
    wird nichts geändert: die MBR wird restauriert, wenn BLKPG scheitert.
    Dafür wurde e2fsprogs (resize2fs) in die defconfig aufgenommen.
  * `dwc_otg.fiq_fsm_mask=0x0E` ist jetzt Default in `cmdline.txt`
    (Non-periodic-Splits laufen nicht mehr durch die FIQ-State-Machine).
  * Nachtrag (Hardware-Test): der Firmware-Default von 700 MHz (kein
    `arm_freq`, kein `over_voltage`) läuft prima - die ganze Clock-Sektion
    wurde aus `config.txt` entfernt.  Der erste fbcp-Restart-Delay in
    `S15fbcp` ist von 2 s auf 0,5 s gesenkt (kürzeres Artefaktfenster nach
    dem Emulator-Start).  `spi-cdiv` bleibt 12.

- **All logs moved to `/var/log`, which is tmpfs: no SD writes while the
  system runs (22 Dec, user request):** `/var/log` is a symlink to `../tmp`
  and `/tmp` is a `tmpfs`, so every log now lives in RAM - the card is only
  written by things that have to persist (ROMs, saves, Kodi `userdata`, the
  core dump).  No mount had to be added, only the paths: `usb-mount`,
  `batocera-kodi` (`kodi.out.log`), `kodi-audio-device.py`, `audio-test`,
  `start-emulationstation` (`es.log`), `S15fbcp` (`fbcp.log`),
  `S16dispmanx-test`, the comments in `config.txt`/`fbcp-ili9341.mk`, and the
  `kodi18` hook that patches `CLog::Init(...)` - it now writes
  `/var/log/kodi.log` *and* rewrites an already applied `/roms/` variant, so
  an existing build tree is converted in place on the next `reconfigure`.
  `/roms/spi-cdiv` and `/roms/panel-half` stay where they are: boot-time
  configuration markers, not logs.
  tmpfs dies with the power, and that is accepted on purpose: there is no
  copy-out helper and no shutdown hook - both were built and then removed
  again at the user's request, because in practice no USB stick is plugged in
  when the box is powered off.  Logs are read from the console while the
  system runs; `dmesg` is available live, and `usb-mount` keeps the ring
  buffer's last 40 lines on every `remove`.  `KODI_DEBUG` is now `""`
  (Kodi's default level): `--debug` was the biggest writer of a session
  (~70 kB/min) and the reason recorded for it was wrong - there is no spdlog
  in Kodi 18.9, `PosixInterfaceForCLog::PrintLogString()` calls `fflush()`
  after every line regardless of level, so a crash still leaves a `kodi.log`
  that is complete up to the crash.  Kept persistent on purpose:
  `/root/.kodi/core` (capped at 150 MB), because a crash has to survive the
  power cycle to be analysed with the cross-gdb.

- **Joystick swap no longer reuses the old mapping in RetroArch:**
  `es-ra` marked its generated profiles, removes them at the start of each
  run, and only writes `input_device_altN` aliases when exactly one joystick
  is connected.  RetroArch ranks an alt-name hit one point above a plain
  `input_device` hit, so with an old `es_input.cfg` entry still present the
  stale profile's `alt1 = <new device name>` beat the correct new profile
  (observed on the second Pi 1 with `Adafruit Rainbow Dongle` ->
  `Adafruit 32u4 Breakout`).  Entries whose device is not connected now get
  their profile rewritten without alias lines (bindings kept).  Test hook:
  `ES_RA_JS_NAMES` overrides the visible js names for QEMU runs.
- **ES/RetroArch now prefer HDMI audio when the display supports it:**
  `cmdline.txt` passes `snd_bcm2835.enable_hdmi=1` (without
  `dtparam=audio=on`, which would also add the Headphones card) so the
  `bcm2835 HDMI 1` ALSA card exists next to the HiFiBerry DAC.
  `/usr/bin/alsa-set-default` uses `/usr/bin/hdmi-audio-supported` (EDID
  query, PCM 48 kHz stereo 16 bit) and rewrites `/etc/asound.conf` at ES
  start: HDMI card if supported, else DAC.  ES and RetroArch both open ALSA
  `default`, so both follow it; Kodi uses the same check in
  `kodi-audio-device.py` (`PI:HDMI` vs `ALSA:default`).  ES start waits
  briefly for both cards because the built-in HDMI card can appear before
  the udev-loaded HiFiBerry modules; the choice is logged to
  `/roms/es.log` (`start-emulationstation: ALSA default -> ...`).
- **ES failed with "Could not initialize EGL" because SDL found vc4**: SDL
  picks its EGL library at runtime with
  `vc4 = access("/sys/module/vc4/", F_OK)` (`SDL_egl.c`) - with `CONFIG_DRM_VC4=y`
  the module entry exists even on the legacy stack, so SDL loaded Mesa's
  `libEGL.so.1`, which then failed with "failed to create dri2 screen" (no DRM
  device).  VC4 is no longer built into the kernel; the legacy firmware
  display does not need it.
- `/opt/vc/lib` is outside the loader path (no ldconfig in the image), so
  `S14vc-libs` links the userland libraries into `/usr/lib` - a manual
  `emulationstation` start failed with "libbrcmEGL.so: cannot open shared
  object file" before that.

Evidence so far:
- DispmanX under fkms: every display id 0-4 fails; without KMS all open at
  640x480.  Hence: full legacy, no fkms.
- Under legacy, fbcp showed console content on the panel (rotated - fixed by
  `DISPLAY_ROTATE_180_DEGREES`, MADCTL 0xE8), and ES failed with an SDL
  kmsdrm error (expected without KMS).
- The device is a Pi 1 **B+** (PWR led on GPIO35, trigger `input`).

Kodi 18 port started (18 Dec): `package/kodi18` exists, `package/ffmpeg40`
builds ffmpeg 4.0.6 into `/opt/ffmpeg40` (next to nothing else - Kodi 21 and
ffmpeg 6.1 were removed from the image, it is 436 MB now).  Kodi 18's own host
tools (TexturePacker, JsonSchemaBuilder) are built from its source tree in a
pre-configure hook.

Kodi 18 progress:
- Host tools (TexturePacker, JsonSchemaBuilder) are compiled directly (g++)
  instead of through their CMakeLists, which expect Kodi's tools/depends
  environment.  Both build.
- Kodi's own configure needs `-DCMAKE_POLICY_VERSION_MINIMUM=3.5` (CMake 4).
- `-DENABLE_PYTHON=OFF`: Kodi 18 wants Python >= 2.7 libraries, the image has
  python3 (Kodi 19 was the python3 switch).  The ES->Kodi mapping does not need
  Kodi's embedded python - `es-input-to-kodi.py` runs on the system python3.
- `crossguid-legacy` package: Kodi 18 includes `<guid.h>` and uses
  `GuidGenerator`; Buildroot's libcrossguid has the newer
  `crossguid/guid.hpp` API.  The package builds the exact upstream commit Kodi
  pins (with the libuuid backend).
- `FindLibDvd.cmake` is patched to take the system branch: Kodi 18 otherwise
  always builds and downloads its own libdvdread/libdvdnav, and those
  downloads fail here.  Both libraries are Buildroot packages and already
  selected.
- `-DWITH_TEXTUREPACKER`/`-DWITH_JSONSCHEMABUILDER` point at the host tools we
  build, so Kodi does not try to `add_subdirectory()` its own versions (which
  expect the tools/depends environment).
- libcpluff is also built by Kodi itself (it is not a Buildroot package) - that
  part works.
- GLES3 headers from Mesa are kept out with `-DOPENGLES3_INCLUDE_DIR=`
  (otherwise Kodi compiles `HAS_GLES=3` against Mesa's GLES3 while GLES2 is
  userland's, and the two conflict on GLsync typedefs).
- **current blocker: taglib 2** - Kodi 18 uses the taglib 1.x API (`TagLib::ulong/uint`, old `IOStream` types, `String::null`); the tree has taglib 2.1. Many call sites across `xbmc/music/tags/`. Either keep patching or add a taglib-legacy package (like fmt5) - probably fewer steps.
- **Earlier blocker: fmt.** Kodi 18 was written for fmt 5.x, the tree has fmt
  12, whose stricter type checking rejects Kodi's format calls
  (`type_is_unformattable_for`).  Either an old fmt package (5.3, header
  template code from 2018 against GCC 14) or patching Kodi's many format
  calls.  This is the kind of dependency a 2019 stack keeps producing; an old
  Buildroot base would have them all in matching versions.

Kodi 18 findings (source 18.9-Leia inspected, not in the repo):
- `cmake/platform/linux/rbpi.cmake` requires `OpenGLES EGL MMAL LibInput
  Xkbcommon` - all present or available, plus `-D_ARMEL
  -DTARGET_RASPBERRY_PI` and `APP_RENDER_SYSTEM=gles`.
- Hard blocker: ffmpeg.  Kodi 18 needs 4.0, the tree has 6.1 (also used by
  VLC).  Either a second ffmpeg package (different soname, can coexist) or
  Kodi's internal ffmpeg.
- Old add-on ABI (peripheral.joystick) affects `es-input-to-kodi.py`.
- GCC 14 compatibility of the 2019 sources is unknown and likely needs
  patches.

# Next Move

1. Flash `2026-12-18.1` and try, one marker at a time:
   - no marker: normal `/dev/fb1` operation with row diffing at 32 MHz -
     check ES/Kodi responsiveness, then copy `/var/log/kms2fb.log` to `/roms/`
     and from there to `dl/`;
   - `/roms/panel-dma`: same, plus the `DMA for the panel` line in the log,
     and a check whether the emulator stutters less and the crackle is gone;
2. Audio evidence while a game plays: `cat /proc/asound/card*/pcm0p/sub0/hw_params`
   and `.../status`, plus the 440 Hz sine test from the console. That decides
   whether the crackle is an XRUN (buffer/CPU) or a clock/power issue.
3. Kodi: `timeout -s KILL 30 ffmpeg -nostdin -an -v info -c:v h264_v4l2m2m
   -i <file> -t 5 -f null -` against the same without `-c:v` (both discard the
   picture; they only measure decode speed), plus `ls /dev/video*` and
   `dmesg | tail` if it hangs.
4. Record the results here and in the README, then commit.

# Relevant Files

- package/kms2fb/src/plane_select.h: the whole plane decision (struct
  `plane_track`, `kodi_rule()`, `plane_pick()`), header-only and free of DRM
  headers so the unit test compiles the shipped code.
- package/kms2fb/src/kms2fb.c: the daemon - plane tracking and
  `planes_dump()`, `lf()`/`log_start()`, de-tiling, blit, change detection,
  `present()` (row diff, half height), stats, `-P fb|direct|both|raw|dma`.
- package/kms2fb/src/panel.c: SPI0 backend - ILI9486 init, polled FIFO loop,
  DMA transfer (mailbox memory, control blocks), backlight/DC/reset pins.
- tests/test_kms2fb_blit.c, tests/test_kms2fb_planes.c: build-gated unit tests
  (`build.sh` refuses to package kms2fb while they fail).
- board/pi1/rootfs-overlay/etc/init.d/S15kms2fb: `LOG=/var/log/kms2fb.log`,
  `KMS2FB_ARGS="-m fit -l $LOG -t 30 -F 20 $PANEL_ARGS $INTERLACE_ARGS"`, the
  panel markers (`/roms/panel-{direct,raw,dma,half}`), `status` branch
  (mode 755 required).
- board/pi1/rootfs-overlay/usr/sbin/usb-mount and
  .../etc/udev/rules.d/60-usb-mount.rules: mount USB media under /media on
  udev events, log to /var/log/usb-mount.log.
- dl/kms2fb.log: latest device log; `dl/ili/` is the fbcp-ili9341 reference.

- configs/pi1_es_kodi_defconfig: main Buildroot configuration (minimal; regenerate with `./build.sh savedefconfig`).
- build.sh: sync/build workflow (PI1_PROJECT_DIR, JOBS), custom-package sync + stale-package cleanup, obsolete `libfreeimage` legacy-block removal, `savedefconfig` target.
- board/pi1/config.txt: firmware/KMS/HDMI/GPU-memory boot settings.
- board/pi1/cmdline.txt: root/console/720p kernel command line (authoritative mode selection under KMS).
- board/pi1/linux.fragment: VC4 KMS, CMA, audio, VCHIQ/V4L2 M2M, input options.
- board/pi1/post-build.sh: removes S50kodi, copies Games/ to /roms.
- board/pi1/post-image.sh: generates genimage.cfg and sdcard.img.
- board/pi1/genimage.cfg.in: 64 MB FAT boot + ext4 rootfs layout.
- board/pi1/rootfs-overlay/usr/bin/batocera-kodi: RAM guard, Kodi launch, exit-code translation.
- board/pi1/rootfs-overlay/usr/bin/start-emulationstation: glob-based device waits with deadline, ALSA default setup, ES launch.
- board/pi1/rootfs-overlay/etc/inittab: BusyBox init, rcS, ES respawn on tty1, serial console.
- board/pi1/rootfs-overlay/etc/retroarch.cfg: RetroPie-parity video/audio input defaults (`video_threaded`, 48 kHz, RGUI).
- board/pi1/rootfs-overlay/root/.emulationstation/es_systems.cfg: gb, gbc, nes (QuickNES), snes (snes9x2002).
- package/libretro-quicknes/libretro-quicknes.mk: plain RetroPie-style build, only `-lm` added.
- package/libretro-snes9x2002/: restored, built with `ARM_ASM=1` and `-Wa,-mimplicit-it=thumb`.
- package/libretro-vice/: C64 core (disabled — VICE is too slow for the ARM1176; `package/libretro-frodo/` was removed from the tree for the same reason).
- board/pi1/rootfs-overlay/usr/bin/es-input-to-kodi.py: ES → Kodi keymaps **and** a generated peripheral.joystick buttonmap for unknown/home-made pads (POSIX awk only, tested with mawk and busybox awk).
- Games/README.md: per-system ROM instructions.
- package/emulationstation/Config.in / emulationstation.mk: ES dependencies and build hooks (no `-DDISABLE_KODI`, so the Kodi menu entry is compiled in).
- README.md / PLAN.md: Pi1/Pi0 documentation and validation checklist.

# Important Context

- Current branch changes were uncommitted when this pass started; commit them once the build and the hardware run are green.
- buildroot/ is git-ignored; buildroot/dl/ is the reusable download cache (203 MB so far — Kodi/Mesa/kernel still to be fetched on a fresh `output/`).
- Buildroot is 2026.02; Kodi package version is 21.3-Omega.
- Buildroot Kodi installs /usr/lib/kodi/kodi.bin, /usr/bin/br-kodi **and**
  its own upstream /usr/bin/kodi launcher. Our overlay still overwrites
  /usr/bin/kodi with a 3-line wrapper, so typing `kodi` and ES's menu both
  end up in batocera-kodi (ES itself calls `batocera-kodi` directly).
- Buildroot's Kodi S50kodi is installed by the package and removed in post-build.
- BR2_DOWNLOAD_FORCE_CHECK_HASHES=n is required because custom git packages lack .hash files.
- eudev init is /etc/init.d/S10udevd; standard rcS starts it.
- SDL2 uses udev automatically when BR2_PACKAGE_HAS_UDEV=y; no SDL_EVDEV_DEVICES workaround is needed.
- vc4-kms-v3d requires avoid_warnings=2; cma-96 overrides the 256 MB default CMA size.
- bcmrpi_defconfig sets DRM/VC4/audio/codec as modules and CONFIG_CMA_SIZE_MBYTES=5; the fragment overrides them to y and CMA 64.
- Kodi exit codes are defined in ApplicationEnums.h: EXITCODE_QUIT=0, POWERDOWN=64, RESTARTAPP=65, REBOOT=66.
- ES launchKodi() deinitializes the window, runs `batocera-kodi <args>` (ApiSystem.cpp:515, hard-coded name), reinitializes, and handles exit codes 10/11 as reboot/shutdown (ApiSystem.cpp:531/535).
- start-emulationstation sets HOME=/root; ES reads /root/.emulationstation/es_systems.cfg and the theme from /etc/emulationstation/themes.
- ES shows "KODI MEDIA CENTER" only when `kodi.enabled=true` **and** `/usr/bin/kodi` exists (GuiMenu.cpp:149 → ApiSystem.cpp:2248 checks the literal path `/usr/bin/kodi`). Both are provided; `DISABLE_KODI` is not set in emulationstation.mk, so `_ENABLE_KODI_` is compiled in.
- RetroPie reference values used for parity: `scriptmodules/libretrocores/lr-{quicknes,snes9x2002,fceumm,snes9x2010}.sh` and `scriptmodules/emulators/retroarch.sh` (`configure_retroarch`).

# commonly break this kind of image

- Kodi 21 on ARMv6: Kodi's ArchSetup.cmake has an explicit arm1176jzf-s branch (NEON off), and Buildroot passes -DENABLE_NEON=OFF, so the ARMv6 target is expected to compile.
- Kernel headers: the Bootlin armv6-eabihf glibc stable 2025.08-1 toolchain provides headers ≥ 5.4, and the kernel-header check script is back to its pristine upstream version — no bypass hack remains.
- Boot layout: the 64 MB FAT partition gets the Pi 1 start.elf/fixup.dat, zImage, DTBs and overlays; vc4-kms-v3d,cma-96 and gpu_mem_512=64 are consistent with the 720p KMS plan.
- Modules: critical drivers (VC4, audio, VCHIQ/codec, input) are built in; S11modules plus eudev handle any remaining hotplug modules.
- Kodi autostart: post-build.sh removes S50kodi, and the ES menu wrapper is the only entry point.
- **Buildroot never uninstalls a deselected package from `output/target`.**
  Turning `BR2_PACKAGE_DROPBEAR` off (or clearing `BR2_SYSTEM_DHCP`) fixes
  `.config`, but the binaries, `S50dropbear` and the generated
  `/etc/network/interfaces` stay in the target tree and end up in
  `sdcard.img`. Deleting the target files is not enough either, because
  `target-finalize` only re-runs when a package install stamp changes.
  Working recipe: delete the stale files from `output/target` **and**
  remove `output/build/<pkg>/.stamp_target_installed` + `.stamp_installed`
  so the install/init step re-runs and rewrites the generated files.
- **`KODI_HOME` must stay unset.** Kodi reads it as its *data* path and
  skips the `<data>/userdata` sanity check when it is set. The binary is
  in `/usr/lib/kodi`, the data in `/usr/share/kodi`
  (`-DINSTALL_PATH="/usr/share/kodi"`); only the latter has `userdata/`,
  `media/` and 53 of the 54 addons. Setting it to the binary dir made
  Kodi die before it could write anything, which showed up as an empty
  `kodi.log`.
- **An empty `kodi.log` is not evidence of a segfault.** Kodi's logger
  does `spdlog::flush_on(spdlog::level::debug)` (xbmc/utils/log.cpp), so
  at the default level records are not flushed to the file. Run with
  `--debug`, and capture stderr separately — `Unable to find path to kodi
  data files!` and `terminate called after throwing…` only ever go to
  stderr, never to kodi.log.

