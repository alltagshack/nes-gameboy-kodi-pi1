################################################################################
#
# libretro-picodrive
#
################################################################################

LIBRETRO_PICODRIVE_VERSION = 1890c2932234c9d30f4cd3851d02228baae8f09e
LIBRETRO_PICODRIVE_SITE = https://github.com/libretro/picodrive.git
LIBRETRO_PICODRIVE_SITE_METHOD = git
LIBRETRO_PICODRIVE_LICENSE = custom (BSD-like, non-commercial)
LIBRETRO_PICODRIVE_LICENSE_FILES = COPYING

# Submodules are mandatory - the build does not work without them:
#   cpu/cyclone            the 68000 ARM assembly core (use_cyclone=1)
#   pico/sound/emu2413     referenced by the sound code
#   pico/cd/libchdr        CHD support (use_libchdr defaults to 1)
#   platform/libpicofe, platform/common/dr_libs
LIBRETRO_PICODRIVE_GIT_SUBMODULES = YES

# Makefile.libretro sets PLATFORM_ZLIB ?= 1, so the compression/CHD paths
# link against zlib.  It is already in the image (libretro-snes9x2002 needs
# it too).
LIBRETRO_PICODRIVE_DEPENDENCIES = zlib

# ---------------------------------------------------------------------------
# Build flags, taken verbatim from RetroPie-Setup's lr-picodrive.sh, which is
# the reference for "runs full speed on a Pi 1":
#
#     platform=armv-armasm use_fame=0 use_cyclone=1 use_sh2drc=1
#     use_svpdrc=1 use_cz80=0 use_drz80=1
#
# platform=armv-armasm is the load-bearing part (Makefile.libretro:408):
#
#   * it matches the plain "armv" branch, which adds only -marm and does NOT
#     set -mcpu / -mfpu / -mfloat-abi.  That matters: Buildroot already
#     passes -mcpu=arm1176jzf-s -mfpu=vfp -mfloat-abi=hard, and a platform
#     branch that injected its own -march would fight it.
#
#   * the "armasm" substring keeps NO_ARM_ASM unset, so the hand-written
#     ARM assembly stays enabled.  Without it (plain "armv") the build
#     silently falls back to C and loses most of the speed advantage that is
#     the whole reason to pick this core on an ARM1176.  Note this is the
#     opposite of libretro-snes9x2002, where ARM_ASM=1 was broken - see the
#     comment in that package.  Here it has to be verified, not assumed,
#     which is what the qemu-arm run in tests/ is for.
#
# use_cyclone=1    68000 core in ARM asm (FAME is the C alternative)
# use_drz80=1      Z80 core in ARM asm (cz80 is the C alternative); RetroPie
#                  picks DrZ80 specifically for armv6
# use_sh2drc=1     SH2 dynamic recompiler (32X / Sega CD)
# use_svpdrc=1     SVP dynamic recompiler (Virtual Racing)
# use_fame=0 / use_cz80=0 - the C alternatives, off
#
# Cross-compile facts that were checked against the sources:
#   * Makefile.libretro:669 sets NO_CONFIG_MAK = yes, so the host-detection
#     config.mak step is skipped entirely.
#   * LD = $(CC) (non-MSVC), so the link step is gcc - the core is pure C
#     (zero .cpp files upstream) and pulls in no libstdc++.  That is why
#     Config.in does not depend on BR2_INSTALL_LIBSTDCPP.
#   * CFLAGS is only ever extended with "+=" in Makefile and
#     Makefile.libretro, so passing TARGET_CFLAGS through the *environment*
#     (in front of $(MAKE), not as a make argument) keeps both our flags and
#     the Makefile's own additions.  A make command-line assignment would
#     clobber the latter.
#
# -Wno-error=incompatible-pointer-types, GCC 14 edition of the same problem
# that libretro-snes9x2002 hit.  With USE_LIBRETRO_VFS the header
# libretro-common/include/streams/file_stream_transforms.h does
# "#define FILE RFILE" (plus #undef/#define for fopen, fread, ...), which is
# *required*: picodrive's mp3dec_start(FILE *) / mp3dec_decode(FILE *) then
# really take an RFILE *, and the stdio calls become retro_fopen/retro_fread.
# The one place it breaks is dr_mp3.h:3362 inside static drmp3_fopen():
#
#     *ppFile = fopen(pFilePath, pOpenMode);   // FILE * assigned to RFILE *
#
# That function belongs to drmp3_open_file(), which picodrive never calls -
# it only uses the low-level drmp3dec_init()/drmp3dec_decode_frame() API in
# platform/common/mp3_drmp3.c, and every reference to drmp3_open_file /
# drmp3_init_file outside dr_mp3.h itself sits in dr_libs/tests/, which is
# not built.  So the mismatch is in dead code, and silencing it as an error
# keeps it visible in the log (rather than -Wno-... which would hide it)
# without touching the VFS transforms that have to stay.
# -Wl,-z,noexecstack + -Wa,--noexecstack: the hand-written/generated ARM
# assembly (pico/m68kif_cyclone.s, cpu/cyclone/Cyclone.s, DrZ80) carries no
# .note.GNU-stack section, so the linker marked the output
# "GNU_STACK ... RWE" - and the loader then refuses to dlopen it:
#
#     FATAL: dlopen(.../picodrive_libretro.so): cannot enable executable
#            stack as shared object requires: Invalid argument
#
# Verified with readelf: picodrive's .so had GNU_STACK RWE while
# snes9x2002/quicknes/gambatte have no GNU_STACK segment at all, and
# pico/m68kif_cyclone.o + cpu/cyclone/Cyclone.o have no .note.GNU-stack.
# Nothing here executes code from the stack, so the flag is pure collateral
# damage of the assembly - but it would have failed on the Pi 1 exactly the
# same way, so it has to be fixed and not worked around at runtime.
# -Wa,--noexecstack fixes the objects themselves, -z noexecstack forces the
# output segment; both are harmless if either alone would do.
# ---------------------------------------------------------------------------
define LIBRETRO_PICODRIVE_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(TARGET_CONFIGURE_OPTS) \
		CFLAGS="$(TARGET_CFLAGS) -Wno-error=incompatible-pointer-types -Wa,--noexecstack" \
		LDFLAGS="-Wl,-z,noexecstack" \
		$(MAKE) -C $(@D) -f Makefile.libretro \
		platform=armv-armasm use_fame=0 use_cyclone=1 \
		use_sh2drc=1 use_svpdrc=1 use_cz80=0 use_drz80=1
endef

define LIBRETRO_PICODRIVE_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/picodrive_libretro.so \
		$(TARGET_DIR)/usr/lib/libretro/picodrive_libretro.so
endef

$(eval $(generic-package))
