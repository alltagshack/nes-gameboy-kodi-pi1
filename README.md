# Raspberry Pi 1 / Zero - EmulationStation + Kodi

## German

Dieses Projekt wurde von mir zusammen mit einem **AI** Tool (OpenCode) entwickelt.
Gründe, warum ich diese Projekt gemacht habe:

- es sollte eine *Alternative für RetroPi* sein und auf dem Pi1 schnell laufen und vor allem sehr *schnell booten* (Buildroot als Basis)
- es sollte nur eine *kleines SD-Image* (unter 500MB) sein und auch *KODI* als Media-Player enthalten
- es sollte sowohl Keyboard, als auch *Joystick Mapping* korrekt an den Emulator und an KODI übergeben
- es sollte, falls ein HDMI-Display mit Audio-Support angeschlossen ist, dieses anstatt *hifiberry-dac* zur Audioausgabe nutzen.
- es sollte einen user-space framebuffer Treiber in einer guten Geschwindigkeit unterstützen, der die Videoausgabe auf ein spezielles *SPI-Display spiegelt*

## English

I developed this project in collaboration with an **AI** tool (OpenCode). Reasons why I created this project:

- It was intended to be an *alternative to RetroPi*, run quickly on the Pi 1, and, above all, *boot very quickly* (based on Buildroot)
- It was meant to be a *small SD image* (under 500 MB) and also include *KODI* as a media player
- It was meant to correctly *map both keyboard and joystick* inputs to the emulator and to KODI
- If an HDMI display with audio support is connected, it should use that display for audio output instead of *hifiberry-dac*
- It should support a user-space framebuffer driver with good performance that *mirrors* the video output *to a special SPI display*

# Details

A minimal 32-bit retro-gaming image for the **Raspberry Pi 1** and
**Raspberry Pi Zero** family (A/B/A+/B+/CM1/Zero/Zero W, BCM2835,
ARM1176JZF-S, ARMv6), built with **Buildroot 2026.02**,
the **Raspberry Pi Linux fork**. The display stack is the **legacy
firmware stack (DispmanX)** — no KMS/DRM/Mesa: the SPI panel is driven by
`fbcp-ili9341` and **Kodi 18** uses the Raspberry Pi platform code (MMAL
hardware video decoding, DispmanX) on top of `vc-userland`.

The image boots straight into **EmulationStation**. Games run through
**RetroArch** with libretro cores. **Kodi 18** is started from the
EmulationStation main menu (`KODI MEDIA CENTER`) and returns to
EmulationStation when it exits.

It is meant to replace the ( ageing ) RetroPie images for Pi 1 and Pi 0.
The emulator cores and RetroArch settings follow RetroPie's armv6 defaults —
see [Platform parity with RetroPie](#platform-parity-with-retropie).

## Supported systems

| System | Core | ROM folder |
| ------ | ---- | ---------- |
| NES | QuickNES | `Games/nes/` |
| Super Nintendo | Snes9x 2002 (ARM-optimised) | `Games/snes/` |
| Sega Mega Drive | PicoDrive (ARM assembly) | `Games/megadrive/` |
| Game Boy | Gambatte | `Games/gb/` |
| Game Boy Color | Gambatte | `Games/gbc/` |

> **Mega Drive: PicoDrive, because it is the Pi 1's core.** RetroPie uses it
> as the *default* on the Pi 1 / Pi 0 and Genesis Plus GX only from the Pi 2
> on (*"lr-picodrive is more suited for use on the Pi 0/Pi 1 due to its
> speed"*). It is built with RetroPie's exact flags —
> `platform=armv-armasm use_fame=0 use_cyclone=1 use_sh2drc=1 use_svpdrc=1
> use_cz80=0 use_drz80=1` — so the hand-written 68000 (Cyclone) and Z80
> (DrZ80) assembly stays enabled. Verified under `qemu-arm`: 10/10 runs of
> 600 frames without a fault, and *ToeJam & Earl* renders its title screen
> with sound. No BIOS is needed for Mega Drive ROMs.
>
> **Speed can only be judged on the Pi 1 itself** — `qemu-arm`'s fps says
> nothing about an ARM1176. If a title turns out to be too slow, the lever is
> the core options (`use_cyclone=0 use_fame=1`, `use_drz80=0 use_cz80=1`
> switch to the C cores), not another emulator.
>

> **C64 is not offered.** Neither Frodo nor VICE reaches full C64 speed on
> the ARM1176 — audible in the SID output. `package/libretro-frodo/` has been
> **removed from the tree** (together with its autostart patch and the
> `Games/c64/` ROMs); VICE stays only as a disabled package
> (`BR2_PACKAGE_LIBRETRO_VICE` is not set).

> **Known issue – QuickNES and some NES ROMs.** `Nes_Ppu_Impl::recalc_sprite_max()`
> (hand-written inline ARM asm) faults with an unaligned `stmib` for certain
> ROM contents: 11 of the 34 ROMs in `Games/nes/` die under `qemu-arm`
> (`Adventures of Lolo`, `Galaga`, `Galaxian`, `Gradius`, `TwinBee`,
> `Bubble Bobble`, `Felix the Cat`, `Kart Fighter`, `Top Gun II`, the SMB3
> hack, `Adventures of Rad Gravity`) while the other 23 run fine. It is
> **not** caused by this project's changes (a page-aligned ROM buffer
> crashes identically) and the games tested on real hardware run. Check
> those titles on the Pi before blaming the image — if they fault there
> too, the fix is a different NES core (`lr-fceumm` is in the tree), not a
> flag.

## Hardware requirements
- Raspberry Pi 1 Model A/B/A+/B+/CM1 or Raspberry Pi Zero / Zero W
  (BCM2835, ARMv6).
- A 512 MB board is strongly recommended (the Pi Zero has 512 MB, the
  original Pi 1 A has 256 MB).
- HDMI display; the firmware is configured for 640x480@60
  (`hdmi_group=2`, `hdmi_mode=4` in `config.txt`), which keeps the UI fluid
  on the single-core ARM1176.
- SD card of at least 1 GB. The image itself is about 436 MB (32 MB boot +
  384 MB root filesystem). Remaining space is used for saves, screenshots
  and additional ROMs.
- Keyboard and/or USB gamepad. The included `es_input.cfg` maps a keyboard
  by default; gamepads can be configured in EmulationStation.

## Get it

Example with some ROMs: [Download via Dropbox](https://www.dropbox.com/scl/fi/4qzms2njenjz93tucm5ft/pi1_ES-and-KODI_20261226.img.7z?rlkey=bjutgsqcwze05mjh3t95ld0hx&st=udqqs2yf&dl=0)

### No network at the boot path

The image deliberately configures **no DHCP** and runs **no SSH server**:
Buildroot's `ifupdown-scripts` would write

```
iface eth0 inet dhcp
  wait-delay 15
```

into `/etc/network/interfaces`, and busybox `ifup` honours that delay — so
booting without an Ethernet cable blocked `S40network` for up to 15 s.
With `BR2_SYSTEM_DHCP` empty only loopback is configured, which comes up
instantly. To re-enable networking, put `BR2_SYSTEM_DHCP="eth0"` (and
optionally `BR2_PACKAGE_DROPBEAR=y`) back into the defconfig.

Logs are **not** written to the SD card while the system runs: they live in
`/var/log`, which is a symlink to `/tmp` (tmpfs, RAM). Read them from the
console (`Ctrl+Alt+F2`) while the box is up - see
[Logs](#logs-everything-in-ram-nothing-on-the-sd-card).

### Diagnosing Kodi

Kodi writes three separate files, and all three are needed:

| File | Written by | Contains |
| ---- | ---------- | -------- |
| `/var/log/kodi.log` | written directly by Kodi (patched in the `kodi18` package) | Kodi's own log at the **default level** (notice and above); the previous file is rotated to `kodi.old.log` |
| `/var/log/kodi.out.log` | `batocera-kodi` (stdout/stderr) | everything *before* the logger is up: `Unable to find path to kodi data files!`, missing-library loader errors, uncaught C++ exceptions, `terminate called…` |
| `/root/.kodi/core` | kernel | core dump, capped at **150 MB** by `RLIMIT_CORE` so it can never fill the fixed 384 MB rootfs - the one diagnostic file that *is* persistent, because a crash has to be analysable after a power cycle |

`/var/log` is tmpfs, so the two logs vanish with the power - read them from
the console while the system runs, e.g. `cat /var/log/kodi.log` (see
[Logs](#logs-everything-in-ram-nothing-on-the-sd-card)).

`KODI_DEBUG=""` in `/usr/bin/batocera-kodi` (the shipped default) means Kodi
logs at `LOG_LEVEL_NORMAL`; put `--debug` back there to get every DEBUG line
while chasing a bug (~70 kB/min). The level does **not** affect completeness:
`PosixInterfaceForCLog::PrintLogString()` calls `fflush()` after every line,
so a crash always leaves a `kodi.log` that is complete up to the crash.

Analyse a core dump on the host with the Buildroot cross-gdb:

```sh
buildroot/output/host/bin/arm-linux-gdb /usr/lib/kodi/kodi-rbpi <core>
(gdb) bt
```

The signature this image produced once, and what it means: `#0
CVideoBuffer::Acquire()` ← `MMAL::CMMALRenderer::AddVideoPicture()` with
`r4 = 0` is a **software decoded** frame reaching the MMAL renderer. A stream
the VideoCore decoder rejects (Theora, e.g. `out.ogv`, logged as `Failed to
commit format … (THEO) EINVAL`) is decoded by FFmpeg, and those frames are
plain `CVideoBufferFFmpeg`, not MMAL buffers — `dynamic_cast<CMMALBuffer*>`
returns NULL and `assert(buffer)` is compiled out. Kodi then exits with
status 139 right after `CRenderManager::Configure`.

Fixed by `package/kodi18/mmal-software-renderer.sh`, run from a
`KODI18_PRE_CONFIGURE_HOOKS` entry: it builds Kodi's GLES software renderer
for `rbpi` (upstream only builds it for android/ios/aml/gbm/wayland),
registers it as the `default` fallback and makes `CMMALRenderer::Create()`
decline frames it cannot present, so `CRenderManager::CreateRenderer()` falls
through to it. Hardware codecs keep going through MMAL unchanged. Software
decoding on a Pi 1 has no NEON, so a 1920x1072 Theora file plays but not
smoothly — that is the hardware, not the patch.

**Do not export `KODI_HOME`.** Kodi uses it as its *data* path and skips
the `<data>/userdata` sanity check when it is set. The binary is in
`/usr/lib/kodi`, the data in `/usr/share/kodi` (see
`-DINSTALL_PATH="/usr/share/kodi"` in the build flags) — only the latter
has `userdata/`, `media/` and the addons.

### Kodi and the 256 MB models

Kodi 18 needs more memory than a 256 MB Pi 1 can provide. The image still
boots and runs EmulationStation on 256 MB boards, but
`/usr/bin/batocera-kodi` refuses to start Kodi when `MemTotal` is below
300000 kB and returns to EmulationStation with a message.

On 512 MB boards the firmware splits memory as follows (`config.txt`):

```
gpu_mem_256=32
gpu_mem_512=64
```

The VPU split is used by the firmware display (DispmanX), fbcp-ili9341's
snapshot buffer and Kodi's MMAL decoder. The kernel reserves no CMA
memory: the legacy stack has no KMS/DRM scanout buffers.

## Logs: everything in RAM, nothing on the SD card

`/var/log` is a symlink to `../tmp` on this image, and `/tmp` is a `tmpfs` —
so every log is written to RAM and **the SD card is never written to while
the system runs**. That is the point: the card only sees writes from things
that have to survive (ROMs, saves, Kodi's `userdata`, the occasional core
dump). `/roms/` still holds the boot-time configuration `/roms/spi-cdiv`
(and, if you create them, `/roms/panel-off` and `/roms/panel-scrub`) - those
are settings, not logs.

The price is that the logs disappear with the power: read them **while the
system runs**, from the console (`Ctrl+Alt+F2`):

```sh
cat /var/log/kodi.log
ls -l /var/log
```

There is deliberately no copy-out helper and no shutdown hook that writes
them to the card — that would defeat the point. Nothing at shutdown is
persisted; the kernel ring buffer is available live as `dmesg`, and
`usb-mount` appends its last 40 lines to `usb-mount.log` on every `remove`.

| File | Written by | Notes |
| ---- | ---------- | ----- |
| `/var/log/kodi.log`, `kodi.old.log` | Kodi | the biggest writer; default level now, `--debug` in `batocera-kodi` for more |
| `/var/log/kodi.out.log` | `batocera-kodi` | stdout/stderr, truncated at every start |
| `/var/log/es.log` | `start-emulationstation` | appended at every ES start |
| `/var/log/usb-mount.log` | udev → `usb-mount` | plus a `dmesg` tail on every `remove` |
| `/var/log/fbcp.log` | `S15fbcp` | panel driver |
| `/var/log/dispmanx-test.log` | `S16dispmanx-test` | one block per boot |
| `/var/log/audio-test.log` | `audio-test` | by hand from the console |
| `/var/log/messages` | busybox `syslogd` | |

Deliberately **not** in RAM: `/root/.kodi/core`, because a crash has to
survive the power cycle to be analysed with the cross-gdb (it is capped at
150 MB so it can never fill the rootfs).

## Kodi integration

- Buildroot's `S50kodi` init script is removed at image build time; Kodi is
  not started at boot.
- `/usr/bin/kodi` exists so EmulationStation enables its Kodi menu entry.
- The real launcher is `/usr/bin/batocera-kodi`, which:
  - blocks Kodi on boards with less than 512 MB RAM;
  - launches `/usr/lib/kodi/kodi-rbpi --standalone -fs -n`;
  - maps Kodi's exit codes to the values EmulationStation understands:
    `64` (power off) → `11` (shutdown), `66` (reboot) → `10` (reboot),
    `65` (restart app) → relaunch Kodi, `0` → back to EmulationStation.
- Kodi 18 renders through the legacy DispmanX display stack with MMAL
  hardware decoding, the same firmware display EmulationStation uses.

### Gamepad in Kodi (including home-made controllers)

`/usr/bin/es-input-to-kodi.py` runs before every Kodi start and converts
EmulationStation's `es_input.cfg` into **three** things:

| Output | Maps |
| ------ | ---- |
| `userdata/keymaps/joystick.xml` | semantic button → Kodi action (`a` → `Select`, `select` → `back`, …) |
| `userdata/keymaps/keyboard.xml` | SDL2 keycode → Kodi key name → action |
| `userdata/addon_data/peripheral.joystick/resources/buttonmaps/xml/<provider>/<name>.xml` | **physical** button id → semantic button |

The last one is what makes home-made controllers work. Kodi does **not**
resolve a buttonmap by file name — it resolves it by *content*:

```cpp
// JustABunchOfFiles.h  – the index is keyed on the parsed <device> record
typedef std::map<CDevice, CButtonMap*> ResourceMap;
m_resources[*resource->Device()] = resource;   // key comes from the XML
...
m_resources.find(deviceInfo);                  // compared with the live pad
```

`RootFileName()` (`MakeSafeUrl(name)[:50] + _v%04X_p%04X + _Nb + _Nh + _Na + _N`)
only matters when *creating* a file, never when looking one up. What
decides is `CDevice::operator<()`, which requires **all eight** fields of
the `<device>` element to equal the live device:

```
Name  Provider  VendorID  ProductID  ButtonCount  HatCount  AxisCount  Index
```

One wrong field and the lookup misses. The consequence is easy to
misread, because the feature list does not come back empty:
`CDatabaseJoystickAPI` always contributes two **motor** features, but
`CAddonButtonMap::CreateLookupTable()` has `default: break` for
`JOYSTICK_FEATURE_TYPE_MOTOR`, so `m_driverMap` stays empty,
`IsEmpty()` returns true, and `InputHandling.cpp:121` opens Kodi's
*"New controller detected"* dialog. So that dialog means
**device record mismatch**, not a missing keymap.

What the logs from a real run (`.kodi` copied into `dl/`) showed — **four
independent errors**, none of which was visible from the source alone:

| # | Wrong | What Kodi actually does on this image | What the script did |
| - | ----- | ------------------------------------- | ------------------- |
| 1 | **The active interface is `linux`, not `udev`** | `Enabling joystick interface "linux"` — `SETTING_LINUX_DRIVER` index 0 = `LINUX`. `CJoystickInterfaceLinux::ScanForJoysticks()` reads **`/dev/input/js*`** with `JSIOCGAXES`/`JSIOCGBUTTONS`/`JSIOCGNAME(128)` and calls only `SetName`/`SetButtonCount`/`SetAxisCount` | probed `/dev/input/event*`, wrote `provider="udev"` |
| 2 | **The device name is not unique** | one pad creates **two** nodes: `event0` (119 buttons) and `event1` (32 buttons / 13 axes) | GUID match returns the *first* hit → `event0`, the wrong node |
| 3 | **`EVIOCGABS` direction** | `_IOR(...)` — read only | used `_IOC_READ\|_IOC_WRITE` → kernel returns `-ENOTTY`, the `except: continue` swallowed it → **every axis count came out 0** while Kodi reported 13 |
| 4 | **Controller profile** | `GetAppearance()` falls back to `buttonMap.size() == 1`, but `CDatabaseJoystickAPI` always contributes `game.controller.default`. A file declaring `game.controller.snes` makes the size **2** → fallback fails → `controllerId = ""` → `Buttonmap not found` | old files declared `game.controller.snes` inside an empty `<configuration />` |

The record is now built from the driver's own source of truth:

```xml
<device name="…" provider="linux" buttoncount="32" axiscount="13">
```

No `vid`/`pid` (the linux driver never calls `SetVendorID`/`SetProductID`,
so `IsVidPidKnown()` is false), no `hatcount` (never set either), counters
read from the js node with the same ioctls. Verified against the file Kodi
itself wrote when the pad was configured by hand: **identical name,
provider, counters, file name and button indices** — only the profile
differs (`game.controller.default` instead of the manually chosen
`snes`), which is correct for each.

For the `udev` variant the counting is rebuilt 1:1 from
`JoystickUdev::GetProperties()` (every bit `0..KEY_MAX-1` into a
`std::map`), and that loop was verified by re-implementing it in C and
comparing against the script over 300 synthetic bitmaps.

Since `Index()` comes from `m_nextJoystickIndex++` and cannot be seen from
outside, a first run writes variants for `index` 0..3; later runs pin it
from the log.

On every run it also parses the previous run's `/root/.kodi/temp/kodi.log`,
which contains Kodi's own

```
Initialized joystick <index>: "<name>", axes: N, hats: N, buttons: N
```

and uses those values verbatim when they match — ground truth from Kodi
itself instead of a re-implementation. The first run (no log yet) falls back
to the ioctls plus the index variants.

If no kernel input device matches the ES `deviceName`, no buttonmap is
written and the log lists every device Kodi *can* see, so the mismatch is
visible in `/var/log/kodi.out.log` instead of failing silently. The
expected `<device>` record is printed there too, so it can be diffed
against the `Initialized joystick …` line in one glance.

**Video playback aborting after a few seconds** (`partial file` →
`eof reading from demuxer`) is a storage problem, not a Kodi problem. Kodi
never crashes in that case: it ends playback cleanly and returns to the
library. The signature in `kodi.log` is very specific — the first read error
is followed by `UDev: Added <mountpoint>` **5.6 s later, every time**
(measured 5597 ms and 5600 ms on two different videos). That is the USB
command timeout followed by a bus reset and re-enumeration of the stick. Check
`dmesg` on the console for `Command failed`, `result=-110` or `USB disconnect`,
and `ls -l <file>` to rule out a truncated copy; `/var/log/usb-mount.log`
carries a `dmesg` tail on every `remove`, which is where the ring buffer ends
up now that nothing is persisted at shutdown.

Measured on 22 Dec: a SanDisk Cruzer Blade dropped off the bus **four times in
16 s** (`usb 1-1.5: USB disconnect` with no preceding host reset, so the
device or the port lost the connection - not the host), each time after
`WARN::dwc_otg_hcd_urb_dequeue:639: Timed out waiting for FSM NP transfer to
complete`, with the ext4 journal aborting and Kodi reporting `eof reading from
demuxer`. Cause was the stick and the power supply, not the software. If it
ever returns, test in this order - all without a rebuild, `/boot` is mounted:
another stick / another port / a shorter cable → `dwc_otg.fiq_fsm_mask=0x0E`
in `/boot/cmdline.txt` → `dwc_otg.fiq_enable=0 dwc_otg.fiq_fsm_enable=0`
(raspberrypi/firmware#1804).

**One limitation, and it is Kodi's, not the script's:** the `linux`
interface has no hats at all (joydev only emits `JS_EVENT_BUTTON` and
`JS_EVENT_AXIS`, and the driver never calls `SetHatCount`). If
`es_input.cfg` maps the d-pad as `type="hat"`, those features can never
fire and the script says so:

```
es-input-to-kodi: WARNING es_input.cfg maps directions as "hat", but
Kodi's "linux" interface reports hatcount=0 (joydev has no hats) - the
d-pad would not respond; configure the d-pad in EmulationStation as
buttons instead
```

The pad this was built for reports its d-pad as buttons, so it is not
affected. Axes and button indices *are* compatible: both SDL2 and joydev
assign them by scanning the key/abs bitmasks in code order.

### Gamepad in RetroArch (`es-ra`)

`es-ra` converts `es_input.cfg` into a RetroArch autoconfig profile in
`/usr/share/retroarch/joypads/<deviceName>.cfg` before every game. Two
rules keep a *different* joystick from picking up the previous one's
mapping:

- Every generated profile carries a `# generated by es-ra` marker and is
  removed at the start of the next run, so a profile for a device that is
  no longer connected cannot linger.
- `input_device_altN` (the alias for a device whose kernel name differs
  from the ES/SDL name) is only written when **exactly one** joystick is
  connected. RetroArch ranks an `input_device_altN` hit one point above a
  plain `input_device` hit, so with two pads an alias in the wrong profile
  would win over the correct profile — that is what made the emulator use
  the old configuration after a joystick swap. Entries in `es_input.cfg`
  whose device is not connected get their profile rewritten without alias
  lines (the bindings themselves stay).

## Platform parity with RetroPie

The image is built to match what current RetroPie images do on the same
hardware, because that is the known-good reference for a Pi 1. Checked
against `RetroPie/RetroPie-Setup` (master):

| Setting | RetroPie (armv6) | This image |
| ------- | ---------------- | ---------- |
| Graphics stack | `vc4-kms-v3d` + Mesa + GLES (Bullseye default) | legacy firmware (DispmanX) + vc-userland GLES/EGL (no KMS) |
| NES default core | `lr-quicknes` (`isPlatform "armv6" && def=1`) | QuickNES |
| SNES default core | `lr-snes9x2002`, built with `ARM_ASM=1` and `-Wa,-mimplicit-it=thumb` | same |
| NES/SNES core *not* used on armv6 | `lr-fceumm`, `lr-snes9x2010` | not used |
| `video_threaded` | `true` for every non-x86 build | `true` |
| `audio_out_rate` | RetroArch default, 48000 Hz | 48000 Hz |
| `menu_driver` | `rgui` | `rgui` |
| `video_fullscreen` | `true` when `mesa` | `true` |

Two details are worth spelling out, because both were wrong before and
both cost visible performance:

- **`ARM_ASM=1`** switches snes9x2002 from the generic C PPU/GFX/tile
  files to the ARM-optimised ones (`Makefile.common`: `ppu.c`, `rops.c`,
  `mode7*.c`, `gfx16.c`, `tile16*.c` and `-DARM_ASM`). Without it the
  core compiles fine but is far too slow on an ARM1176.
- **`video_threaded = true`** is RetroPie's default on every non-x86
  platform. On a single core it keeps the GL present path from stalling
  the emulation loop.

## Status

- [x] ARMv6 hard-float Buildroot defconfig (`configs/pi1_es_kodi_defconfig`,
      minimal — regenerate with `./build.sh savedefconfig`)
- [x] Raspberry Pi kernel fork, `bcmrpi` defconfig, Pi 1 **and Pi Zero** DTBs
- [x] Legacy display stack (DispmanX): `vc-userland` GLES/EGL/MMAL,
      SDL2 RPI video driver, no KMS/DRM/Mesa/libdrm/GBM
- [x] ALSA with dynamic card selection: HDMI when the connected display
      advertises PCM audio (EDID), otherwise the HiFiBerry DAC — the same
      policy for EmulationStation/RetroArch and Kodi
- [x] eudev for SDL2/Kodi libinput
- [x] EmulationStation, RetroArch and the RetroPie armv6 core set
      (QuickNES, Snes9x 2002 with `ARM_ASM=1`, Gambatte)
- [x] RetroArch parity with RetroPie (`video_threaded`, 48 kHz audio, RGUI)
- [x] Kodi 18.9 (Leia) with Raspberry Pi platform code (MMAL hardware
      decoding, DispmanX), ALSA **and joystick support** — built; runtime
      validation on hardware in progress
- [x] Kodi RAM guard and exit-code translation
- [x] No DHCP and no SSH server: boot never waits for an Ethernet
      carrier/IP (`wait-delay 15` would have cost up to 15 s)
- [x] ~~C64 via **Frodo**~~ — **removed**: Frodo does not reach full
      C64 speed on the ARM1176 (audible in the SID output), and the package
      has been deleted from the tree (VICE stays disabled in the defconfig)
- [x] Kodi gamepad support that also covers **home-made controllers**:
      ES keymap → `keymaps/joystick.xml` + `keymaps/keyboard.xml`, plus a
      generated `addon_data/peripheral.joystick/resources/buttonmaps/esmap-*.xml`
      so an unknown device gets a buttonmap at all
- [x] FAT boot partition + ext4 root filesystem (`sdcard.img`)
- [x] SPI panel (3.5" ILI9486, 480x320) driven by `fbcp-ili9341` via
      DispmanX: single-core tuning (`SINGLE_CORE_BOARD`, hardware-chained DMA,
      single-rectangle diff), runtime SPI clock divisor (`/roms/spi-cdiv`),
      optional panel scrub (`/roms/panel-scrub`), logs in `/var/log` (tmpfs)
- [x] `Games/<system>/` → `/roms/<system>/` copy during the build
- [x] Build completes end to end → `buildroot/output/images/sdcard.img`
      (436 MB: 32 MB FAT boot + 384 MB ext4 rootfs)
- [x] Static image validation: all four libretro cores, Kodi stack,
      overlay scripts, `/roms/{gb,gbc,nes,snes}`, six DTBs
      including both Pi Zero variants, `S50kodi` removed,
      no `eth0`/dropbear anywhere
- [ ] Runtime validation on physical Raspberry Pi 1 hardware:
      boot time, ES fluidity, NES/SNES speed and sound, Kodi start/exit,
      Kodi shutdown/reboot, 256-MB guard, gamepad in Kodi

## Repository layout

```
.
├── Games/                     ROMs copied into the image (not tracked by git)
├── build.sh                   configure / build / clean entry point
├── buildroot/                 Buildroot source tree (git-ignored)
├── buildroot/dl/              Buildroot download cache (git-ignored)
├── dl/                        Buildroot release tarball (git-ignored)
├── configs/
│   └── pi1_es_kodi_defconfig
├── board/pi1/
│   ├── config.txt             firmware boot config (legacy DispmanX, HDMI, gpu_mem)
│   ├── cmdline.txt            kernel command line (root device, consoles, HDMI audio card)
│   ├── linux.fragment         no KMS/DRM: fbcon, audio, VCHIQ/MMAL, input
│   ├── genimage.cfg.in        32 MB FAT boot + ext4 rootfs layout
│   ├── post-build.sh          removes S50kodi, copies Games/ to /roms/
│   ├── post-image.sh          generates genimage.cfg and sdcard.img
│   └── rootfs-overlay/
│       ├── etc/inittab        starts rcS, respawns EmulationStation on tty1
│       ├── etc/retroarch.cfg  Pi 1 video/audio/input defaults, RGUI
│       ├── etc/init.d/          S12cpu-perf (governor), S13expand-rootfs,
│       │                       S14vc-libs, S15fbcp (panel), S16dispmanx-test
│       ├── root/.emulationstation/  systems, settings, input mapping
│       └── usr/bin/           start-emulationstation, alsa-set-default,
│                              batocera-kodi, kodi, kodi-audio-device.py,
│                              es-ra, es-input-to-kodi.py
└── package/                   custom Buildroot packages
    ├── emulationstation/      ROCKNIX emulationstation-next fork
    ├── retroarch/             RetroArch (DispmanX/VideoCore, RGUI)
    ├── sdl2/                  Buildroot SDL2 with --enable-video-rpi
    ├── vc-userland/           GLES/EGL/bcm_host/MMAL in /opt/vc (libegl/libgles provider)
    ├── expand-rootfs/         first-boot grow of the root partition (MBR + BLKPG)
    ├── fbcp-ili9341/          SPI panel driver via DispmanX
    ├── kodi18/, ffmpeg40/, fmt5/, taglib-legacy/, crossguid-legacy/
    ├── kodi-peripheral-joystick/  Leia addon: joystick drivers + button maps
    ├── retroarch-joypad-autoconfig/
    ├── libretro-quicknes/     NES
    ├── libretro-snes9x2002/   SNES (ARM_ASM=1)
    ├── libretro-gambatte/     GB / GBC
    ├── libretro-vice/         C64 (disabled, not built)
    ├── libretro-mame2003plus/ Arcade (built only if enabled, no system entry)
    └── libfreeimage/          ES image loading
```

`package/Config.in` does **not** exist on purpose: `build.sh` registers
every `package/*/Config.in` in Buildroot's own `package/Config.in`, so a
second, never-included copy would only be misleading.

## Building

Build host requirements are the usual Buildroot set. On Debian/Ubuntu:

```sh
sudo apt install build-essential git cpio unzip rsync bc file bzip2 perl \
    libncurses-dev python3 python3-pyelftools wget curl \
    dosfstools mtools
```

Then:

```sh
./build.sh                 # full build
./build.sh menuconfig      # adjust the configuration
./build.sh savedefconfig   # write the .config back to configs/ (minimal)
./build.sh clean           # remove the build output
```

The build downloads Buildroot 2026.02 and uses `buildroot/dl/` as the source
cache. A first full build (toolchain, kernel, VLC, Kodi) takes several
hours on a quad-core host.

The finished image is:

```
buildroot/output/images/sdcard.img
```

Flash it with:

```sh
sudo dd if=buildroot/output/images/sdcard.img of=/dev/sdX bs=4M status=progress && sync
```

Replace `/dev/sdX` with the SD card device (not a partition).

**A larger card is used automatically:** the image is 436 MB, but on the
first boot `S13expand-rootfs` grows the ext4 root partition to the end of the
card and resizes the filesystem online (`resize2fs`) - no reboot, no unmount.
It works by rewriting the MBR entry and updating the running kernel through
`BLKPG` (`package/expand-rootfs/`), the same approach as `growpart`. The FAT
boot partition stays at 32 MB, and an existing extra partition on the card is
never grown into. Both steps are idempotent, so later boots do nothing.

## Installing games and BIOS files

Copy ROMs into the matching folder under `Games/` and rebuild the image.
`Games/<system>/` becomes `/roms/<system>/` on the device. See
[Games/README.md](Games/README.md) for per-system details.

In the image `/roms` and everything in it are owned by **uid 1000 / gid 100**
(`users`): directories are `2775` (setgid), files `0664` — so uid 1000 and
group 100 can edit files such as `/roms/spi-cdiv` or the panel markers
without root. The setgid bit makes files created at runtime inherit group
100, and every script that writes a log into `/roms` uses `umask 0002`, so
new logs are `0664 root:100` as well. The ownership is applied by
`board/pi1/post-fakeroot.sh` (registered as `BR2_ROOTFS_POST_FAKEROOT_SCRIPT`)
inside Buildroot's fakeroot pass, right before the ext4 image is created.

- **NES / SNES:** plain ROM dumps, no BIOS required.
- **Game Boy / Game Boy Color:** both use the Gambatte core.

### USB storage

A stick plugged in at runtime is mounted under `/media/<label>` by
`/usr/sbin/usb-mount`, which `/etc/udev/rules.d/60-usb-mount.rules` starts on
the partition's `add` event (and unmounts on `remove`). This is needed because
Kodi mounts nothing itself: its `CUDevProvider`
(`xbmc/platform/linux/storage/UDevProvider.cpp`) reads `/proc/mounts` and only
lists devices that are *already* mounted, so without the mount a stick is
announced ("device found") and never appears in "Files".

FAT32 works out of the box (vfat is built into the kernel); exFAT, NTFS
(`ntfs3` - `blkid` says `ntfs`, the script translates it) and the UTF-8 name
tables are shipped as modules and are loaded on demand by `mount`. ext4 is
built into the kernel as well, so a stick formatted with it works directly.
The mount point is `/media/<label>` (sanitised to a plain directory name), or
`/media/<device>` when the partition has no label.  `udev` runs the script as
**root**, so the filesystem is mounted as root (Kodi runs as root too; vfat
gets `umask=000`, so its files are world-readable anyway).

What happened is logged to `/var/log/usb-mount.log` (tmpfs): udev throws
away the output of `RUN` programs, and without the log a silent failure looks
exactly like the rule never firing.  No log file at all means the script was
never started (old image, or the udev rule did not match).  Each `remove` also
appends the last 40 kernel messages, because that is where the reason for a
device going away is visible.

## Boot configuration

Both boot files live on the FAT partition and can be edited without
rebuilding:

- `config.txt` — overlays, GPU memory split (`gpu_mem_256=32`,
  `gpu_mem_512=64`), `disable_overscan=1`, HDMI hotplug/drive flags.  **No
  clock line at all**: the firmware default (700 MHz, stock voltage) is used,
  and `S12cpu-perf` leaves the governor on `ondemand`.  Earlier values
  (`arm_freq=900` + `over_voltage=2`, then 800) are gone - the lighter fbcp
  (`SINGLE_CORE_BOARD`) removed the need for them, and they were the main
  reason the board needed a stiff 5 V supply.  If audio ever crackles under
  load, raise `arm_freq` first, voltage only after that.  `core_freq=500` and
  `core_freq_min=500` are not used either: the first never raised the running
  clock, the second stopped the board from booting at all.  fbcp scales
  `/roms/spi-cdiv` for `core_freq`, so re-adding it is safe for the panel.
- `cmdline.txt` — root device and consoles, plus
  `snd_bcm2835.enable_hdmi=1` to register the HDMI ALSA card (no `video=`
  parameter on the legacy stack) and `dwc_otg.fiq_fsm_mask=0x0E`.  The mask
  keeps non-periodic split transactions (control/bulk to full-speed devices
  behind the hub) out of the FIQ state machine, which is where
  `Timed out waiting for FSM NP transfer to complete` is produced.
  Periodic splits, high-speed isochronous and the interrupt-split hack stay
  in the FIQ (`0x0F` is the driver default, bit 0 is the one cleared).
- The FAT boot partition is mounted at **`/boot`** on every boot
  (`/etc/fstab`: `/dev/mmcblk0p1` → `/boot`, mounted by `mount -a` in
  inittab), so `config.txt` and `cmdline.txt` can be edited on the device
  itself. FAT has no real permissions — the mount options
  `uid=1000,gid=100,umask=000` only synthesize them, so the boot files show
  up writable by uid 1000 (and by root, as always).
- The HDMI mode is selected by the firmware from `config.txt`:
  `hdmi_group=2` / `hdmi_mode=4` = DMT 640x480@60. A TV often shows this
  4:3 signal in a window: scaling it to the TV panel is the *TV's* job,
  not the Pi VideoCore's. For a fullscreen picture use CEA 720p instead
  (`hdmi_group=1`, `hdmi_mode=4`), which every TV upscales to its panel;
  the SPI panel keeps working because fbcp scales the larger source down.
  The trade-off is that ES and RetroArch render at 1280x720, so the UI is
  slower on the single-core ARM1176.

The device tree files on the boot partition include
`bcm2708-rpi-zero.dtb` and `bcm2708-rpi-zero-w.dtb`, so the same image
boots on a Pi Zero without changes.

### Audio: HDMI when the display supports it, otherwise the HiFiBerry DAC

```
dtoverlay=hifiberry-dac
```

and in `cmdline.txt`:

```
snd_bcm2835.enable_hdmi=1
```

The HiFiBerry DAC is the default output. If a connected HDMI display
advertises stereo 48 kHz PCM audio in its EDID, HDMI is used instead — on
EmulationStation/RetroArch and in Kodi alike:

- `/usr/bin/hdmi-audio-supported` asks the firmware TV service
  (`vc_tv_hdmi_audio_supported()` for PCM, 2 channels, 48 kHz, 16 bit).
- `start-emulationstation` runs `/usr/bin/alsa-set-default`, which rewrites
  `/etc/asound.conf` on every start: if the check succeeds and the
  `bcm2835 HDMI` ALSA card exists, the default PCM points to that card,
  otherwise to the HiFiBerry. The decision is logged to `/var/log/es.log`.
  EmulationStation (SDL_mixer) and RetroArch (`audio_device = "default"`)
  both open ALSA's `default`, so both follow this routing.
- `kodi-audio-device.py` applies the same decision before every Kodi start
  and writes `audiooutput.audiodevice`: `PI:HDMI` when HDMI audio is
  supported, otherwise `ALSA:default` (the HiFiBerry via `/etc/asound.conf`).
  It logs its choice to `/roms/kodi.out.log`.
- Both paths pin the selected card to 48 kHz in `/etc/asound.conf` (Kodi's
  `PI:HDMI` sink uses the firmware audio route directly).

`dtparam=audio=on` is deliberately **absent**: it would also enable the
unused `bcm2835 Headphones` card. `snd_bcm2835.enable_hdmi=1` registers only
the HDMI card; the base DTB already passes
`snd_bcm2835.enable_headphones=0`. Card numbers are looked up by name in
`/proc/asound/cards` rather than hard-coded.

There is no `hifiberry_dac.c` in this kernel and no
`obj-$(CONFIG_SND_BCM2708_SOC_HIFIBERRY_DAC)` line in its Makefile; that
Kconfig symbol exists only to `select SND_RPI_SIMPLE_SOUNDCARD`. The overlay
creates `compatible = "hifiberry,hifiberry-dac"` plus a `ti,pcm5102a` codec
node, and both aliases are present in `modules.alias`:

```
of:N*T*Chifiberry,hifiberry-dac -> snd_soc_rpi_simple_soundcard
of:N*T*Cti,pcm5102a             -> snd_soc_pcm5102a
```

so udev autoloads them. GPIO18–21 (I2S) do not collide with the display
overlay (GPIO17/22/24/25).

Crackling is a latency question, not a driver question: the audio thread must
be woken in time to refill the ALSA buffer. The kernel is therefore built with
full preemption and a 250 Hz tick (`CONFIG_PREEMPT=y`, `CONFIG_HZ_250=y` in
`linux.fragment`; the bcmrpi default is voluntary preemption at 100 Hz), and
RetroArch buffers 64 ms (`audio_latency` in `retroarch.cfg`), and the DAC
is pinned to 48 kHz in `/etc/asound.conf`.

### SPI panel: 3.5" Waveshare ILI9486, 480x320

The panel is driven by **fbcp-ili9341** (package `fbcp-ili9341`, init script
`S15fbcp`), part of the legacy firmware display stack. `config.txt` has **no
`dtoverlay=piscreen`** (fbcp drives SPI0 and the panel itself: DC, reset,
init, hardware MADCTL orientation) and no `vc4-kms-v3d`. `/roms/panel-off`
disables fbcp at boot.

How it works:

* fbcp opens the DispmanX display (ids 0–4 are tried; without KMS id 0 is
  the firmware display), snapshots the GPU-composited 640x480 picture as
  RGB565, scales it to the panel and compares it against the last frame that
  was sent. Unchanged pixels are not sent at all.
* The build uses `SINGLE_CORE_BOARD=ON`, i.e. exactly what upstream tunes for
  a Pi Zero/1: GPU-vsync driven snapshots, **all transfers via DMA** (the
  hardware chains the chunks itself, the CPU is not involved), no
  interlacing, and a **single changed rectangle** instead of many spans. The
  single-rectangle diff is hand-written ARMv6 assembly upstream; GCC 14
  rejects it, so `package/fbcp-ili9341/coarse-diff-c.h` provides a C version
  with the same contract (wired in by `FBCP_ILI9341_COARSE_DIFF_IN_C`).
* The scaled framebuffer width is rounded up to a multiple of 16 pixels
  (432 instead of 427 - 1.2% wider, invisible). Both fast paths need it: the
  DMA pixel copy requires 16-pixel task widths, and the framebuffer stride
  (`RoundUpToMultipleOf(width*2, 32)`) is only tight - which the coarse diff
  requires - for a 16-aligned width. At 427 the stride was 864 instead of 854,
  so the coarse diff silently ran the slow per-row fallback.
* The SPI clock is set at runtime from `/roms/spi-cdiv` (first number in the
  file, comments allowed): the BCM2835 SPI clock is `core / cdiv`, and the
  divisor in the file is **relative to a 250 MHz core** — fbcp scales it to
  the core clock the firmware actually reports, so `core_freq=` in
  `config.txt` does not change the panel clock. Values: `12` = 20.8 MHz
  (shipped, and the divisor the hardware actually got all along),
  `16` = 15.6 MHz, `8` = 31.25 MHz (too fast: only the first DMA chunk
  arrives). A full 480x320 frame is 307200 bytes — about 148 ms at 20.8 MHz.
  fbcp's pacing (`spiUsecsPerByte`) is derived from the **current** core
  clock, not from the max-turbo rate: with `core_freq=500` the firmware
  reports `current=250 / max=500`, and dividing by the max halved every
  estimate, which made fbcp push frames twice as fast as the bus could drain
  them — that was the choppy picture, not the SPI clock itself.
  The shipped file carries the measured values in its comments.
* `/roms/panel-scrub` (opt-in, off by default) re-sends one quarter of the
  panel every 500 ms, round robin, so a stale fragment from a corrupted SPI
  transfer cannot stay on screen forever. It costs constant SPI traffic and
  power even on a static picture, so create the marker only when fragments
  are actually seen (`touch /roms/panel-scrub`, then reboot).
  Half-height mode (`/roms/panel-half`) was removed: it existed only for
  that fragment workaround and halved the picture.
* The log is `/var/log/fbcp.log` (tmpfs). The
  statistics line reports transferred rows/bytes and timing.

Diagnose from the console or by looking at `/var/log/fbcp.log`:

```sh
cat /var/log/fbcp.log
/etc/init.d/S15fbcp status    # pid, disabled marker, last log lines
ps | grep fbcp                # running?
cat /roms/spi-cdiv            # active divisor (even, 4-1024)
```

The first lines of `/var/log/fbcp.log` should show the allocated DMA channels,
`Relevant source display area size with overscan cropped away: 640x480`, the
480x320 panel geometry and `All initialized, now running main loop...`. A
crash before that is recorded by S15fbcp as `fbcp exited after 2 s with
status ...`.

**Why KMS was removed.** The project used to run KMS (`vc4-kms-v3d`) with
Mesa VC4/GLES, `SDL2_KMSDRM`, and a `kms2fb` daemon that copied the DRM
scanout to an fbtft panel. That route failed the acceptance criteria: audio
crackled, emulator frame rate was too low, and Kodi could not reliably
reach the Pi's hardware H.264 decoder (Kodi 21/ffmpeg 6.1 has no MMAL path).
The legacy DispmanX stack was switched to instead: GLES/EGL and MMAL come
from `vc-userland` in `/opt/vc`, fbcp reads the GPU-composited picture
directly, and Kodi 18 uses the Raspberry Pi platform code. KMS, Mesa,
libdrm, GBM, `kms2fb` and their unit tests are no longer part of the
project; the kernel has no DRM/KMS, no CMA and no V4L2 M2M media stack.

## Getting a shell on the device

There is no SSH on this image, and EmulationStation consumes F1–F4, so
`Ctrl+Alt+Fn` does not get through to the kernel. A VT switch would have
been the wrong tool anyway: the legacy SDL2 RPI backend does not handle VT
switching, so suspending ES mid-flight is not something to rely on.

Instead there is a built-in entry:

1. On the system view press **SELECT** → the **QUICK ACCESS** menu opens.
2. Choose **CONSOLE** and confirm with **YES**.
3. EmulationStation exits, `inittab` respawns `start-emulationstation`, and
   that script finds the marker `/tmp/es-console` and runs a shell **on
   tty1** instead of ES. The display — HDMI, and the SPI panel through
   `fbcp` — shows that shell.
4. Type **`exit`** to return to EmulationStation.

The marker lives in `/tmp`, which is a `tmpfs` (see `/etc/fstab`), so a
power cycle can never leave the device booting into a console instead of
ES. It is consumed before the shell starts, so every `exit` returns to ES.

The implementation is a small patch,
`package/emulationstation/0003-console-entry-in-quick-access.patch`; it
deliberately does **not** call `chvt`, because nothing in the image provides
it (`BR2_PACKAGE_KBD` is off).

`inittab` also keeps `tty2::askfirst:/bin/sh` and `tty3::askfirst:/bin/sh`
as a second route — worth a `Ctrl+Alt+F2` on a keyboard ES does not grab —
plus `ttyAMA0::askfirst:/bin/sh` for a serial adapter.

### Diagnosing audio

```sh
cat /proc/asound/cards           # HiFiBerry and bcm2835 HDMI card present?
aplay -l                         # which cards ALSA offers
cat /etc/asound.conf             # which one is "default" (comment says why)
/usr/bin/hdmi-audio-supported    # EDID check: supported=1 -> HDMI wins
grep -E "ALSA default|start-emulationstation" /var/log/es.log
grep "kodi-audio-device" /var/log/kodi.out.log
speaker-test -t sine -c 2 -f 440 # audible test on the default device
```

`/etc/asound.conf` is rewritten by `alsa-set-default` on every ES start:
HDMI wins when the display advertises PCM audio, otherwise the HiFiBerry
DAC is used. If `/proc/asound/cards` shows no `hifiberr` entry, the overlay
did not bind — check
`dmesg | grep -i -E "hifiberry|simple-soundcard|pcm5102a"`. If the
`bcm2835 HDMI` card is missing, check that `cmdline.txt` still contains
`snd_bcm2835.enable_hdmi=1` (and that the kernel was built with
`CONFIG_SND_BCM2835=y`).

## Legal

This repository tracks **no ROMs, BIOS images or other copyrighted
firmware**. Only the `Games/` folder structure is tracked by git; local ROM
files placed there are git-ignored and are not part of the repository. You
are responsible for supplying game material you have the right to use.
