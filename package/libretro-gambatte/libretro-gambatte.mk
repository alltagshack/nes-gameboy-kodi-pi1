################################################################################
#
# libretro-gambatte
#
################################################################################

LIBRETRO_GAMBATTE_VERSION = d9d6cd06382d1ced30de34d56d3609452323dab1
LIBRETRO_GAMBATTE_SITE = https://github.com/libretro/gambatte-libretro.git
LIBRETRO_GAMBATTE_SITE_METHOD = git
LIBRETRO_GAMBATTE_LICENSE = GPL-2.0
LIBRETRO_GAMBATTE_LICENSE_FILES = COPYING

# Only toolchain entry points: passing CFLAGS/CXXFLAGS/LDFLAGS on the
# make command line would override the Makefile's own flags (GNU make
# gives command-line variables precedence over `+=`, silently dropping
# its include paths - "savestate.h not found").
#
# NEVER hand-build with different flags and then let build.sh continue:
# leftover .o files from a failed manual run (e.g. one compiled without
# -DHAVE_NETWORK) change the SaveState struct layout, get linked into
# the core and cause SIGSEGV139 in setInitState() on the device.
# If that happens: make libretro-gambatte-dirclean (in buildroot/)
# before rebuilding.
LIBRETRO_GAMBATTE_MAKE_OPTS = \
	CC="$(TARGET_CC)" \
	CXX="$(TARGET_CXX)" \
	platform=unix

define LIBRETRO_GAMBATTE_BUILD_CMDS
	$(MAKE) -C $(@D) -f Makefile.libretro \
		$(LIBRETRO_GAMBATTE_MAKE_OPTS)
endef

define LIBRETRO_GAMBATTE_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/gambatte_libretro.so \
		$(TARGET_DIR)/usr/lib/libretro/gambatte_libretro.so
endef

$(eval $(generic-package))
