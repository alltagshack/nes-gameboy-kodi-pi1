#!/bin/bash
# Build script for the Raspberry Pi 1 EmulationStation + Kodi image
#
# Usage:
#   ./build.sh                      # Full incremental build
#   ./build.sh menuconfig           # Configure packages
#   ./build.sh savedefconfig        # Save .config back to configs/
#   ./build.sh rebuild <package>    # Rebuild one package after source/patch change
#   ./build.sh reconfigure <package># Re-run configure + build after .mk/flag change
#   ./build.sh clean --yes          # Full clean (rarely needed - see AGENTS.md)
#
# Selective builds: do NOT wipe the whole output or delete a package's build
# directory for ordinary changes.  Buildroot's <pkg>-rebuild / <pkg>-reconfigure
# targets re-use the existing source and object files; see AGENTS.md.  A full
# clean forces a complete rebuild (Kodi alone ~43 min, kernel ~30 min).

set -e

BUILDROOT_DIR="buildroot"
CONFIG="pi1_es_kodi_defconfig"
BOARD_DIR="board/pi1"
BUILDROOT_VERSION="2026.02"

cd "$(dirname "$0")"

# Absolute path from here on.  The script cd's into $BUILDROOT_DIR further
# down (before the build), so a relative path would silently resolve against
# the wrong directory afterwards - which is exactly how Step 1b once looked
# for buildroot/buildroot/.config and found nothing.
BUILDROOT_DIR="$(pwd)/$BUILDROOT_DIR"
# Only *our* packages may be inspected for stale artifacts; Buildroot's own
# package/ holds ~1500 entries whose Config.in files have several "config"
# symbols each, so "head -1" would pick the wrong one.
PI1_PACKAGE_DIR="$(pwd)/package"

# Exported for board/pi1/post-build.sh, which copies Games/<system>/ into the
# target root filesystem as /roms/<system>/.
export PI1_PROJECT_DIR="$(pwd)"

# Check if Buildroot exists, download if missing
if [ ! -d "$BUILDROOT_DIR" ]; then
    echo "Buildroot not found. Downloading $BUILDROOT_VERSION..."
    mkdir -p dl
    curl -sL -o "dl/buildroot-${BUILDROOT_VERSION}.tar.gz" \
        "https://buildroot.org/downloads/buildroot-${BUILDROOT_VERSION}.tar.gz"
    mkdir -p "$BUILDROOT_DIR"
    tar xf "dl/buildroot-${BUILDROOT_VERSION}.tar.gz" \
        -C "$BUILDROOT_DIR" --strip-components=1
    echo "Buildroot ${BUILDROOT_VERSION} extracted to $BUILDROOT_DIR"
fi

# Remove files from targets that no longer exist in this branch.
rm -rf "$BUILDROOT_DIR/board/orangepi-zero2w"
rm -f "$BUILDROOT_DIR/configs/orangepi_zero2w_defconfig"

# Sync defconfig (repo copy is the source of truth)
echo "Syncing defconfig..."
mkdir -p "$BUILDROOT_DIR/configs"
cp "configs/${CONFIG}" "$BUILDROOT_DIR/configs/"

# Sync board files (Buildroot references buildroot/board/)
echo "Syncing board files..."
# Overlay scripts must be executable.  Buildroot copies file modes
# verbatim, so a script written by a tool that creates 0644 files lands
# non-executable and init silently skips it.  Anything starting with a
# shebang is meant to be run; git stores the bit as well, so the fix also
# survives a fresh clone.
while IFS= read -r f; do
    [ -f "$f" ] || continue
    if [ "$(head -c2 "$f")" = '#!' ] && [ ! -x "$f" ]; then
        chmod +x "$f"
        echo "overlay: made ${f#"$BOARD_DIR/"} executable"
    fi
done < <(find "$BOARD_DIR/rootfs-overlay" -type f)

rm -rf "$BUILDROOT_DIR/$BOARD_DIR"
mkdir -p "$BUILDROOT_DIR/$BOARD_DIR"
cp -a "${BOARD_DIR}/." "$BUILDROOT_DIR/${BOARD_DIR}/"

# Validate our own packages before syncing them.  Buildroot derives the
# Kconfig symbol and the make variable prefix from the *package directory
# name* (pkg-generic.mk: $(2)_KCONFIG_VAR = BR2_PACKAGE_$(2)), so a typo in
# either one is not an error - the package is simply never built, with no
# warning at all.  That is exactly how libretro-quicknes went missing
# (symbol and variables were spelled LIBRETRO_QUICKES, without the N).
echo "Checking custom package naming..."
for pkg in package/*/; do
    pkgname=$(basename "$pkg")
    expect_sym="BR2_PACKAGE_$(printf '%s' "$pkgname" | tr 'a-z-' 'A-Z_')"
    expect_var="$(printf '%s' "$pkgname" | tr 'a-z-' 'A-Z_')_VERSION"

    if [ -f "$pkg/Config.in" ]; then
        sym=$(grep -m1 -oE '^config [A-Z0-9_]+' "$pkg/Config.in" | awk '{print $2}')
        if [ "$sym" != "$expect_sym" ]; then
            echo "ERROR: $pkgname/Config.in defines '$sym'," >&2
            echo "       but Buildroot looks for '$expect_sym' - the package would never be built." >&2
            exit 1
        fi
    fi

    mkm=$(ls "$pkg"*.mk 2>/dev/null | head -1)
    if [ -n "$mkm" ] && ! grep -q "^${expect_var}[[:space:]]*=" "$mkm"; then
        echo "ERROR: $(basename "$mkm") does not define '$expect_var'," >&2
        echo "       but Buildroot looks for it - the package would never be built." >&2
        exit 1
    fi
done
echo "  all package names consistent"

# Sync custom packages into the Buildroot tree
echo "Syncing custom packages..."

# Remove custom packages that were synced by an earlier run but no longer
# exist in this repository.  buildroot/package is shared with upstream, so
# we can only clean up what we tracked ourselves - otherwise stale package
# directories (and their Kconfig entries) survive a package removal.
SYNC_LIST="$BUILDROOT_DIR/.pi1-synced-packages"
# Packages of ours that shadow an upstream one of the same name (a modified
# copy of Buildroot's SDL2, say).  They must never be removed here: deleting
# the directory would delete Buildroot's own package with it - which is what
# happened once and broke the next build.
SHADOW_LIST="$BUILDROOT_DIR/.pi1-shadowed-packages"
touch "$SHADOW_LIST"
if [ -f "$SYNC_LIST" ]; then
    while IFS= read -r pkgname; do
        [ -n "$pkgname" ] || continue
        if [ ! -d "package/$pkgname" ]; then
            if grep -qx "$pkgname" "$SHADOW_LIST"; then
                echo "  Kept $pkgname (shadows a Buildroot package)"
                continue
            fi
            rm -rf "$BUILDROOT_DIR/package/$pkgname"
            echo "  Removed stale package dir $pkgname"
        fi
    done < "$SYNC_LIST"
fi

for pkg in package/*/; do
    pkgname=$(basename "$pkg")
    # Remember whether this shadows an upstream package before overwriting it.
    if [ -d "$BUILDROOT_DIR/package/$pkgname" ] && \
       { [ ! -f "$SYNC_LIST" ] || ! grep -qx "$pkgname" "$SYNC_LIST"; }; then
        grep -qx "$pkgname" "$SHADOW_LIST" || echo "$pkgname" >> "$SHADOW_LIST"
    fi
    rm -rf "$BUILDROOT_DIR/package/$pkgname"
    mkdir -p "$BUILDROOT_DIR/package/$pkgname"
    cp -a "${pkg%/}/." "$BUILDROOT_DIR/package/$pkgname/"
    # Make the package visible in Buildroot's Kconfig
    if [ -f "$BUILDROOT_DIR/package/$pkgname/Config.in" ] && \
       ! grep -q "package/$pkgname/Config.in" "$BUILDROOT_DIR/package/Config.in"; then
        sed -i "0,/source \"package\/xorcurses\/Config.in\"/s//&\n\tsource \"package\/$pkgname\/Config.in\"/" \
            "$BUILDROOT_DIR/package/Config.in"
        if ! grep -q "source \"package/$pkgname/Config.in\"" "$BUILDROOT_DIR/package/Config.in"; then
            echo "ERROR: could not register $pkgname in Buildroot's package/Config.in" >&2
            echo "       (anchor 'source \"package/xorcurses/Config.in\"' not found?)" >&2
            exit 1
        fi
        echo "  Added Kconfig entry for $pkgname"
    fi
done

# Remember which package directories we own, so the cleanup above can
# remove them again once they disappear from this repository.
ls -1 package/ > "$SYNC_LIST"

# --- package patches are applied once, at the .stamp_patched step ---------
# Buildroot never re-checks them: adding or editing a patch in package/<x>/
# would otherwise silently have no effect (same class as the stale boot
# files below).  Drop the build directory of any package whose patch is
# newer than its .stamp_patched.
for pkg in "$PI1_PACKAGE_DIR"/*/; do
    pkgname=$(basename "$pkg")
    # NB: no "set --" here - build.sh dispatches on "$1" much further down,
    # and clobbering the positional parameters would send it down the wrong
    # branch.  A non-matching glob stays a literal, hence the -e guard.
    has_patch=0
    for pfile in "$pkg"*.patch; do
        if [ -e "$pfile" ]; then has_patch=1; break; fi
    done
    [ "$has_patch" = 1 ] || continue
    for bdir in "$BUILDROOT_DIR/output/build/${pkgname}-"*; do
        [ -f "$bdir/.stamp_patched" ] || continue
        for pfile in "$pkg"*.patch; do
            if [ -e "$pfile" ] && [ "$pfile" -nt "$bdir/.stamp_patched" ]; then
                rm -rf "$bdir"
                echo "$pkgname: patch changed, forcing re-patch"
                break
            fi
        done
    done
done

# --- rpi-firmware: config.txt/cmdline.txt are read once, at install time ---
# BR2_PACKAGE_RPI_FIRMWARE_CONFIG_FILE points at board/pi1/*.txt, but the
# package knows nothing about those files: nothing in its stamp changes when
# they do, so the copy in output/images/rpi-firmware/ silently goes stale.
# It did - the installed files kept their original timestamp while the
# sources were already newer.  Drop the build directory when either boot
# file is newer than what was installed, so the copy is redone.
if ls -d "$BUILDROOT_DIR"/output/build/rpi-firmware-* >/dev/null 2>&1; then
    for fwfile in config.txt cmdline.txt; do
        fwsrc="$PWD/$BOARD_DIR/$fwfile"
        fwdst="$BUILDROOT_DIR/output/images/rpi-firmware/$fwfile"
        if [ -f "$fwsrc" ] && [ -f "$fwdst" ] && [ "$fwsrc" -nt "$fwdst" ]; then
            rm -rf "$BUILDROOT_DIR"/output/build/rpi-firmware-*
            echo "rpi-firmware: $fwfile changed, forcing reinstall"
            break
        fi
    done
fi

# Buildroot still ships a legacy Kconfig entry for libfreeimage
# ("libfreeimage is unmaintained and has been removed") which does
# `select BR2_LEGACY`.  Our repository provides libfreeimage as a custom
# package under the *same* symbol name, so enabling it also sets
# BR2_LEGACY=y - and Makefile.legacy then aborts every make invocation with
#   $(error "You have legacy configuration in your .config! ...")
# Drop the obsolete legacy entry instead of fighting it with a sed on
# .config.  Idempotent: a no-op once the entry is gone (e.g. on a future
# Buildroot that no longer has it).
LEGACY_CFG="$BUILDROOT_DIR/Config.in.legacy"
if [ -f "$LEGACY_CFG" ] && grep -q '^config BR2_PACKAGE_LIBFREEIMAGE$' "$LEGACY_CFG"; then
    awk '
        BEGIN { skip = 0 }
        /^config BR2_PACKAGE_LIBFREEIMAGE$/ { skip = 1; next }
        skip == 1 && ($0 ~ /^$/ || $0 ~ /^(config |comment |menu |endmenu|choice|endchoice)/) { skip = 0 }
        skip == 1 { next }
        { print }
    ' "$LEGACY_CFG" > "$LEGACY_CFG.tmp"
    mv "$LEGACY_CFG.tmp" "$LEGACY_CFG"
    echo "  Removed obsolete legacy Kconfig entry for libfreeimage"
fi

# Drop Kconfig source lines whose package directory no longer exists
CFG="$BUILDROOT_DIR/package/Config.in"
if [ -f "$CFG" ]; then
    grep -o 'source "package/[^"]*/Config.in"' "$CFG" | sort -u > "$CFG.entries"
    while IFS= read -r srcline; do
        pkgname=$(printf '%s' "$srcline" | sed 's|source "package/||; s|/Config.in"||')
        if [ ! -d "$BUILDROOT_DIR/package/$pkgname" ]; then
            grep -vF "package/$pkgname/Config.in" "$CFG" > "$CFG.tmp"
            mv "$CFG.tmp" "$CFG"
            echo "  Removed stale Kconfig entry for $pkgname"
        fi
    done < "$CFG.entries"
    rm -f "$CFG.entries"
fi

cd "$BUILDROOT_DIR"

case "${1:-}" in
    menuconfig)
        echo "Running menuconfig..."
        make "$CONFIG"
        make menuconfig
        ;;
    savedefconfig)
        # Export the *current* .config (as edited by ./build.sh menuconfig)
        # back to the minimal defconfig in configs/.  Do not re-apply the
        # defconfig first - that would discard the menuconfig changes.
        if [ ! -f .config ]; then
            echo "ERROR: no buildroot/.config yet - run './build.sh menuconfig' first." >&2
            exit 1
        fi
        echo "Regenerating configs/${CONFIG} from the current .config..."
        make savedefconfig
        cp defconfig "../configs/${CONFIG}"
        rm -f defconfig
        echo "Written to configs/${CONFIG}"
        ;;
    rebuild)
        if [ -z "${2:-}" ]; then
            echo "Usage: $0 rebuild <package>" >&2
            exit 1
        fi
        echo "Rebuilding $2 (build + install, keeping configure/objects)..."
        make "$2-rebuild"
        ;;
    reconfigure)
        if [ -z "${2:-}" ]; then
            echo "Usage: $0 reconfigure <package>" >&2
            exit 1
        fi
        echo "Reconfiguring $2 (configure + build + install, incremental)..."
        make "$2-reconfigure"
        ;;
    clean)
        if [ "${2:-}" != "--yes" ]; then
            echo "ERROR: './build.sh clean' deletes the entire Buildroot output and forces a full rebuild (hours)." >&2
            echo "For one package use instead:" >&2
            echo "  ./build.sh reconfigure <package>   # after .mk / configure flag changes" >&2
            echo "  ./build.sh rebuild <package>       # after source/patched content changes" >&2
            echo "If a full clean is really intended: ./build.sh clean --yes" >&2
            exit 1
        fi
        echo "Cleaning build directory..."
        make clean
        ;;
    *)
        echo "=== Building Raspberry Pi 1 EmulationStation + Kodi Image ==="
        echo "Config: $CONFIG"
        echo ""

        # Step 1: Apply defconfig
        echo "Step 1: Applying defconfig..."
        make "$CONFIG"

        # Step 1b: Remove artifacts of deselected custom packages
        #
        # Buildroot never uninstalls a package that gets turned off - what it
        # installed stays in output/target and is packed into sdcard.img.
        # libretro-frodo survived the C64 removal exactly that way:
        #   BR2_PACKAGE_LIBRETRO_FRODO was not set, yet frodo_libretro.so was
        #   still in the image.  (output/target is also never re-synced from
        #   scratch, so this recurs on every deselection.)
        #
        # The symbol is read from the package's Config.in and the installed
        # files from its INSTALL_TARGET_CMDS, so the list maintains itself
        # when packages are added or removed.
        echo "Step 1b: Removing artifacts of deselected custom packages..."
        CFG="$BUILDROOT_DIR/.config"
        if [ -f "$CFG" ]; then
            found_stale=0
            for pkg in "$PI1_PACKAGE_DIR"/*/; do
                pkgname=$(basename "$pkg")
                # ${pkg} braucht die Klammer: "$pkgConfig.in" wuerde auf die
                # (nicht existierende) Variable $pkgConfig zugegriffen.
                mk="${pkg}${pkgname}.mk"
                cfgin="${pkg}Config.in"
                [ -f "$mk" ] && [ -f "$cfgin" ] || continue

                # e.g. BR2_PACKAGE_LIBRETRO_VICE (present but deselected)
                sym=$(sed -n 's/^[[:space:]]*config[[:space:]]\{1,\}\(BR2_PACKAGE_[A-Z0-9_]*\).*/\1/p' \
                        "$cfgin" | head -1)
                [ -n "$sym" ] || continue
                # Still enabled -> nothing to do.  Ausdruecklich als if, nicht
                # "grep -q ... && continue": unter "set -e" ist der Status
                # einer && -Liste, deren letzter Zweig nicht lief, heikel.
                if grep -q "^${sym}=y$" "$CFG"; then
                    continue
                fi

                while IFS= read -r rel; do
                    rel=${rel#\$\(TARGET_DIR\)/}
                    [ -n "$rel" ] || continue
                    f="$BUILDROOT_DIR/output/target/$rel"
                    # -f statt -e: some INSTALL_TARGET_CMDS mention
                    # directories (usr/bin/, .../joypads/).  Those must never
                    # be removed here - only regular files belong to a
                    # package, the directories are shared.
                    if [ -f "$f" ]; then
                        rm -f "$f"
                        echo "  removed $rel  ($sym is not set, package $pkgname)"
                        found_stale=1
                    fi
                done < <(grep -o '$(TARGET_DIR)/[^[:space:]]*' "$mk" 2>/dev/null)
            done
            [ "$found_stale" = 1 ] || echo "  none"
        else
            # Not silent: a skipped cleanup means stale files reach the image.
            echo "  WARNING: $CFG not found, cleanup skipped" >&2
        fi

        # Step 2: Build
        echo "Step 2: Building (this may take a while)..."
        make -j"${JOBS:-$(nproc)}"

        echo ""
        echo "=== Build complete! ==="
        echo "Image: $BUILDROOT_DIR/output/images/sdcard.img"
        echo ""
        echo "To write to SD card:"
        echo "  sudo dd if=$BUILDROOT_DIR/output/images/sdcard.img of=/dev/sdX bs=4M status=progress && sync"
        echo ""
        echo "Replace /dev/sdX with your SD card device!"
        ;;
esac
