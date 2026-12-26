################################################################################
#
# fmt5 - fmt 5.3 for Kodi 18, next to the tree's fmt 12
#
################################################################################
#
# Kodi 18 formats values that fmt 9+ rejects at compile time
# ("type_is_unformattable_for").  Installing the old version under its own
# prefix keeps it apart from fmt 12, and Kodi gets the include/lib paths
# explicitly (-DFMT_INCLUDE_DIR, -DFMT_LIBRARY_RELEASE).

FMT5_VERSION = 5.3.0
FMT5_SITE = $(call github,fmtlib,fmt,$(FMT5_VERSION))
FMT5_LICENSE = MIT
FMT5_LICENSE_FILES = LICENSE.rst
FMT5_INSTALL_STAGING = YES

# Older cmake_minimum_required than CMake 4 accepts.
FMT5_CONF_OPTS = \
	-DCMAKE_INSTALL_PREFIX=/opt/fmt5 \
	-DFMT_TEST=OFF \
	-DFMT_DOC=OFF \
	-DCMAKE_POLICY_VERSION_MINIMUM=3.5

$(eval $(cmake-package))
