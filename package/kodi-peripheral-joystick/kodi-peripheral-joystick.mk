################################################################################
#
# kodi-peripheral-joystick - Kodi 18 (Leia) joystick case addon
#
################################################################################
#
# This shadows Buildroot's kodi-peripheral-joystick package, which tracks the
# current Kodi (Omega).  Kodi 18 loads binary addons built against the Leia
# addon API, so the 1.4.9-Leia tag is installed instead - without it Kodi has
# no joystick interface at all and the ES mapping (es-input-to-kodi.py) has
# nothing to attach to.

KODI_PERIPHERAL_JOYSTICK_VERSION = 1.4.9-Leia
KODI_PERIPHERAL_JOYSTICK_SITE = $(call github,xbmc,peripheral.joystick,$(KODI_PERIPHERAL_JOYSTICK_VERSION))
KODI_PERIPHERAL_JOYSTICK_LICENSE = GPL-2.0+
KODI_PERIPHERAL_JOYSTICK_DEPENDENCIES = kodi18 tinyxml udev

# Kodi 18's exported addon headers (Peripheral.h/PeripheralUtils.h) use
# uint16_t without including <cstdint>, which GCC 13+ no longer pulls in
# transitively - same fix as the kodi18 package.  KodiConfig.cmake rebuilds
# CMAKE_CXX_FLAGS from $ENV{CXXFLAGS}, so the flag has to go through the
# environment (not -DCMAKE_CXX_FLAGS).
KODI_PERIPHERAL_JOYSTICK_CONF_ENV = \
	CXXFLAGS="$(TARGET_CXXFLAGS) -include cstdint"

# Point CMake explicitly at the Kodi 18 install: an old Kodi 21 KodiConfig.cmake
# in the build output's staging /usr/lib/kodi/cmake would otherwise be picked
# first (it gave the addon the wrong 21.3 SONAME).  KodiConfig.cmake's module
# path uses target paths, so the staging module dir is passed explicitly too.
KODI_PERIPHERAL_JOYSTICK_CONF_OPTS = \
	-DKodi_DIR=$(STAGING_DIR)/usr/share/kodi/cmake \
	-DCMAKE_MODULE_PATH=$(STAGING_DIR)/usr/share/kodi/cmake \
	-DKODI_INCLUDE_DIR=$(STAGING_DIR)/usr/include/kodi

$(eval $(cmake-package))
