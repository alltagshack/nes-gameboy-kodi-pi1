################################################################################
#
# libretro-quicknes
#
################################################################################

LIBRETRO_QUICKNES_VERSION = 058d66516ed3f1260b69e5b71cd454eb7e9234a3
LIBRETRO_QUICKNES_SITE = https://github.com/libretro/QuickNES_Core.git
LIBRETRO_QUICKNES_SITE_METHOD = git
LIBRETRO_QUICKNES_LICENSE = GPL-2.0+
LIBRETRO_QUICKNES_LICENSE_FILES = LICENSE

LIBRETRO_QUICKNES_DEPENDENCIES = zlib

# Built exactly like RetroPie does it for armv6
# (scriptmodules/libretrocores/lr-quicknes.sh: plain "make"), i.e. with the
# toolchain flags coming in through the environment via TARGET_CONFIGURE_OPTS
# (-O2 -fPIC ...) plus the Makefile's own "CFLAGS/CXXFLAGS += $(fpic)
# $(DEFINES)", which is where -D__LIBRETRO__ comes from.
#
# Do NOT add a make command-line CFLAGS/CXXFLAGS assignment here: it would
# override the Makefile's += lines and drop -D__LIBRETRO__ and -fPIC.
#
# Only -lm is added explicitly.  The QuickNES Makefile links with
# -Wl,-no-undefined and does not add libm itself.
define LIBRETRO_QUICKNES_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(TARGET_CONFIGURE_OPTS) \
		LDFLAGS="$(TARGET_LDFLAGS) -lm" \
		$(MAKE) -C $(@D) -f Makefile platform=unix
endef

define LIBRETRO_QUICKNES_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/quicknes_libretro.so \
		$(TARGET_DIR)/usr/lib/libretro/quicknes_libretro.so
endef

$(eval $(generic-package))
