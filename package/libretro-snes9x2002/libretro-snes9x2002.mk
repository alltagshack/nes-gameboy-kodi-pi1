################################################################################
#
# libretro-snes9x2002
#
################################################################################

LIBRETRO_SNES9X2002_VERSION = 6ffbf9ef4f0063e1f1b78a40d10c50fc52f2524c
LIBRETRO_SNES9X2002_SITE = https://github.com/libretro/snes9x2002.git
LIBRETRO_SNES9X2002_SITE_METHOD = git
LIBRETRO_SNES9X2002_LICENSE = LGPL-2.1+
LIBRETRO_SNES9X2002_LICENSE_FILES = COPYING

LIBRETRO_SNES9X2002_DEPENDENCIES = zlib

# ARM_ASM=0 on purpose - see below.
#
# RetroPie builds this core with `ARM_ASM=1` for armv6, and so did we at
# first, but with GCC 14 (Bootlin armv6-eabihf stable 2025.08) that build
# is broken: every run dies with SIGSEGV inside
#   S9xUpdateScreen()  <- gfx16.c, only compiled when ARM_ASM=1
# Measured with a qemu-arm libretro harness (15 runs of Earthworm Jim,
# 120 frames each):
#   ARM_ASM=1  ->  0 OK, 15 Segmentation fault
#   ARM_ASM=0  -> 15 OK,  0 Segmentation fault
# The fault is a wild pointer dereference (base register 0x41907000, loop
# counter 0xffe00307), i.e. something in the hand-written render path gets
# a garbage value - not the `non_zero is used uninitialized` warning, which
# is a false positive (the variable is a "+r" output of the asm).
#
# Dropping -Wa,-mimplicit-it=thumb made no difference (still 15/15), so
# this is not an assembler-mode problem; the object is plain ARM
# (readelf: push {r4, r5, lr}).
#
# ARM_ASM=0 selects the portable C renderers (ppu_.c, gfx.c, tile.c)
# instead of ppu.c, rops.c, mode7*.c, gfx16.c, tile16*.c.  That is slower
# than the ARM path but it is the only variant that actually runs.  If SNES
# turns out to be too slow on the Pi 1, the next step is to debug
# S9xUpdateScreen in gfx16.c - not to flip this flag back blindly.
#
# -Wno-error=incompatible-pointer-types: GCC 14 promoted that diagnostic
# from a warning to an error (tile renderer function pointers whose second
# parameter is "int" where the typedef says "uint32").  On ARM EABI
# int/unsigned int are passed identically, so it is harmless - and keeping
# it as a warning leaves the diagnostics visible in the build log.
#
# CFLAGS is passed as an *environment* variable in front of $(MAKE): a make
# command-line assignment would override the Makefile's own "CFLAGS += ..."
# lines and drop -D__LIBRETRO__, -fPIC and the include paths.
define LIBRETRO_SNES9X2002_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(TARGET_CONFIGURE_OPTS) \
		CFLAGS="$(TARGET_CFLAGS) -Wno-error=incompatible-pointer-types" \
		$(MAKE) -C $(@D) -f Makefile platform=unix ARM_ASM=0
endef

define LIBRETRO_SNES9X2002_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/snes9x2002_libretro.so \
		$(TARGET_DIR)/usr/lib/libretro/snes9x2002_libretro.so
endef

$(eval $(generic-package))
