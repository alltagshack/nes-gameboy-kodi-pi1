################################################################################
#
# libretro-vice
#
################################################################################

LIBRETRO_VICE_VERSION = 9d7983826ea792f6cce7fdfe6c09488129c6f886
LIBRETRO_VICE_SITE = https://github.com/libretro/vice-libretro.git
LIBRETRO_VICE_SITE_METHOD = git
LIBRETRO_VICE_LICENSE = GPL-2.0+
LIBRETRO_VICE_LICENSE_FILES = COPYING

LIBRETRO_VICE_DEPENDENCIES = zlib

LIBRETRO_VICE_MAKE_OPTS = \
	CC="$(TARGET_CC)" \
	CXX="$(TARGET_CXX)" \
	platform=unix

define LIBRETRO_VICE_BUILD_CMDS
	CFLAGS="$(TARGET_CFLAGS) -D_GNU_SOURCE" \
	CXXFLAGS="$(TARGET_CXXFLAGS) -D_GNU_SOURCE" \
	LDFLAGS="$(TARGET_LDFLAGS)" \
	$(MAKE) -C $(@D) -f Makefile \
		$(LIBRETRO_VICE_MAKE_OPTS)
endef

define LIBRETRO_VICE_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/vice_x64_libretro.so \
		$(TARGET_DIR)/usr/lib/libretro/vice_x64_libretro.so
endef

$(eval $(generic-package))
