################################################################################
#
# libretro-mame2003plus
#
################################################################################

LIBRETRO_MAME2003PLUS_VERSION = dff0ba63654f4e93a24182e8aa018b174357a3e8
LIBRETRO_MAME2003PLUS_SITE = https://github.com/libretro/mame2003-plus-libretro.git
LIBRETRO_MAME2003PLUS_SITE_METHOD = git
LIBRETRO_MAME2003PLUS_LICENSE = GPL-2.0+
LIBRETRO_MAME2003PLUS_LICENSE_FILES = LICENSE

LIBRETRO_MAME2003PLUS_DEPENDENCIES = zlib

define LIBRETRO_MAME2003PLUS_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(TARGET_CONFIGURE_OPTS) \
		$(MAKE) -C $(@D) -f Makefile platform=unix
endef

define LIBRETRO_MAME2003PLUS_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/mame2003_plus_libretro.so \
		$(TARGET_DIR)/usr/lib/libretro/mame2003_plus_libretro.so
endef

$(eval $(generic-package))
