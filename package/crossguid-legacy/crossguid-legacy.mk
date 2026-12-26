################################################################################
#
# crossguid-legacy - the crossguid Kodi 18 needs (guid.h, GuidGenerator)
#
################################################################################
#
# Kodi 18 includes <guid.h> and uses GuidGenerator (xbmc/utils/StringUtils.cpp).
# Buildroot's libcrossguid has moved to crossguid/guid.hpp with a different
# API, and Kodi's own download of the old version (mirrors.kodi.tv) is not
# reachable here - hence this package, built from the upstream repository at
# the exact commit Kodi pins.

CROSSGUID_LEGACY_VERSION = 8f399e8bd4
CROSSGUID_LEGACY_SITE = $(call github,graeme-hill,crossguid,$(CROSSGUID_LEGACY_VERSION))
CROSSGUID_LEGACY_LICENSE = MIT
CROSSGUID_LEGACY_LICENSE_FILES = LICENSE
CROSSGUID_LEGACY_INSTALL_STAGING = YES
CROSSGUID_LEGACY_DEPENDENCIES = util-linux

# GUID_LIBUUID is the Linux backend of the library (see linux.sh upstream).
define CROSSGUID_LEGACY_BUILD_CMDS
	$(TARGET_CXX) $(TARGET_CXXFLAGS) $(TARGET_LDFLAGS) -std=c++11 \
		-DGUID_LIBUUID -fPIC -shared -I$(@D) \
		-o $(@D)/libcrossguid.so $(@D)/guid.cpp -luuid
endef

define CROSSGUID_LEGACY_INSTALL_STAGING_CMDS
	$(INSTALL) -D -m 0644 $(@D)/guid.h $(STAGING_DIR)/usr/include/guid.h
	$(INSTALL) -D -m 0755 $(@D)/libcrossguid.so \
		$(STAGING_DIR)/usr/lib/libcrossguid.so
endef

define CROSSGUID_LEGACY_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/libcrossguid.so \
		$(TARGET_DIR)/usr/lib/libcrossguid.so
endef

$(eval $(generic-package))
