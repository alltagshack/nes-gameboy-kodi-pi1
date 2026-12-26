#!/bin/sh
# Raspberry Pi 1 post-build script.
#
# Called by Buildroot as:
#   post-build.sh <target-dir> [BR2_ROOTFS_POST_SCRIPT_ARGS ...]
#
# - disables Buildroot's Kodi init script (Kodi is started from the ES menu)
# - copies the ROMs from the project's Games/ directory to /roms/<system>/
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_DIR="${1:-${TARGET_DIR:?no target dir}}"

# The board directory is synced into buildroot/board/pi1 before the build,
# so search upwards for the project root (the directory holding Games/ and
# configs/).  build.sh also exports PI1_PROJECT_DIR as a shortcut.
PROJECT_DIR="${PI1_PROJECT_DIR:-}"
if [ -z "${PROJECT_DIR}" ]; then
	dir="${SCRIPT_DIR}"
	while [ "${dir}" != "/" ]; do
		if [ -d "${dir}/Games" ] && [ -d "${dir}/configs" ]; then
			PROJECT_DIR="${dir}"
			break
		fi
		dir="$(dirname "${dir}")"
	done
fi
GAMES_DIR="${PROJECT_DIR:+${PROJECT_DIR}/Games}"

# Kodi is intentionally not started at boot.  EmulationStation owns the
# display and starts Kodi from its main menu.
rm -f "${TARGET_DIR}/etc/init.d/S50kodi"

# Mount point for the FAT boot partition (see /etc/fstab: /dev/mmcblk0p1 ->
# /boot).  The rootfs overlay cannot ship an empty directory, so create it
# here; "mount -a" in inittab then mounts it on every boot.
install -d -m 0755 "${TARGET_DIR}/boot"

# --- Games ------------------------------------------------------------------
# Everything below Games/<system>/ ends up in /roms/<system>/, including a
# system/ subdirectory with user-supplied BIOS files (e.g. for VICE).
if [ -n "${GAMES_DIR}" ] && [ -d "${GAMES_DIR}" ]; then
	for d in "${GAMES_DIR}"/*/; do
		[ -d "${d}" ] || continue
		system="$(basename "${d}")"
		install -d "${TARGET_DIR}/roms/${system}"
		rsync -a \
			--exclude='.gitkeep' \
			--exclude='README*' \
			"${d}" "${TARGET_DIR}/roms/${system}/"
	done
fi

exit 0
