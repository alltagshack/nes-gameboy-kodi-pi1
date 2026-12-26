################################################################################
#
# taglib-legacy - taglib 1.13 for Kodi 18, next to the tree's taglib 2
#
################################################################################
#
# Kodi 18 was written against the taglib 1.x API.  The tree has taglib 2,
# which removed the typedefs and changed the IOStream signatures, so the old
# version is installed under its own prefix and Kodi gets the paths
# explicitly (-DTAGLIB_INCLUDE_DIR, -DTAGLIB_LIBRARY_RELEASE).

TAGLIB_LEGACY_VERSION = v1.13.1
TAGLIB_LEGACY_SITE = $(call github,taglib,taglib,$(TAGLIB_LEGACY_VERSION))
TAGLIB_LEGACY_LICENSE = LGPL-2.1+ (taglib), MPL-1.1 (some files)
TAGLIB_LEGACY_LICENSE_FILES = COPYING.LGPL COPYING.MPL
TAGLIB_LEGACY_INSTALL_STAGING = YES

TAGLIB_LEGACY_CONF_OPTS = \
	-DCMAKE_INSTALL_PREFIX=/opt/taglib1 \
	-DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
	-DBUILD_SHARED_LIBS=ON \
	-DBUILD_EXAMPLES=OFF \
	-DBUILD_TESTING=OFF \
	-DWITH_ZLIB=OFF

$(eval $(cmake-package))
