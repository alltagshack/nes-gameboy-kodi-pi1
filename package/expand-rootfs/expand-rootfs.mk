################################################################################
#
# expand-rootfs
#
################################################################################

EXPAND_ROOTFS_VERSION = 1.0
EXPAND_ROOTFS_LICENSE = MIT

# Local package: the source is expand-rootfs.c right next to this file (the
# whole package directory is synced into buildroot/package by build.sh, and
# TOPDIR is buildroot/).
EXPAND_ROOTFS_SITE = $(TOPDIR)/../package/expand-rootfs
EXPAND_ROOTFS_SITE_METHOD = local

# resize2fs is what grows the filesystem after the partition.
EXPAND_ROOTFS_DEPENDENCIES = e2fsprogs

define EXPAND_ROOTFS_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) \
		-o $(@D)/expand-rootfs $(@D)/expand-rootfs.c
endef

define EXPAND_ROOTFS_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/expand-rootfs $(TARGET_DIR)/usr/sbin/expand-rootfs
endef

$(eval $(generic-package))
