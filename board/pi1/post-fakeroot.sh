#!/bin/sh
# Runs inside Buildroot's fakeroot script (BR2_ROOTFS_POST_FAKEROOT_SCRIPT),
# after the blanket "chown -R 0:0" and right before mkfs.ext4 -d copies the
# tree into the image: whatever is chowned/chmod'ed here is what ends up in
# sdcard.img - no real root needed on the build host.
#
# /roms is user data (spi-cdiv, panel markers, logs, ROMs): writable by
# uid 1000 (owner) and group 100 ("users").  Directories get the setgid bit
# so files created at runtime inherit the group, files get 0664 (owner and
# group can write, everyone can read).  The log-writing scripts use
# "umask 0002", so the logs they create at runtime get the same 0664/root:100.
set -e

TARGET_DIR="${1:?no target dir}"

if [ -d "${TARGET_DIR}/roms" ]; then
	chown -R 1000:100 "${TARGET_DIR}/roms"
	find "${TARGET_DIR}/roms" -type d -exec chmod 2775 {} +
	find "${TARGET_DIR}/roms" -type f -exec chmod 0664 {} +
fi

exit 0
