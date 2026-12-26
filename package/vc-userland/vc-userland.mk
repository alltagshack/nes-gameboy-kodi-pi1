################################################################################
#
# vc-userland
#
################################################################################

# Pinned commit: the project is unmaintained (last upstream activity 2021), so
# master can move without notice.
VC_USERLAND_VERSION = a54a0dbb2b8dcf9bafdddfc9a9374fb51d97e976
VC_USERLAND_SITE = $(call github,raspberrypi,userland,$(VC_USERLAND_VERSION))
VC_USERLAND_LICENSE = BSD-3-Clause
VC_USERLAND_LICENSE_FILES = LICENCE
VC_USERLAND_INSTALL_STAGING = YES
# Provider of the Buildroot virtual packages: GLES/EGL live in /opt/vc.
VC_USERLAND_PROVIDES = libegl libgles

# cmake_minimum_required(2.8) is older than CMake 4 accepts, hence the policy
# override.  Everything installs into /opt/vc (VMCS_INSTALL_PREFIX), which is
# where the firmware stack, Kodi and fbcp look for it.
VC_USERLAND_CONF_OPTS = \
	-DARM64=OFF \
	-DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
	-DVMCS_INSTALL_PREFIX=/opt/vc

# Only the libraries are wanted: the applications and test programs in
# host_applications/ cost megabytes and are never run.
# Link order fix: brcmegl.pc lists -lbrcmEGL before -lbrcmGLESv2, but
# libbrcmEGL needs the khrn_* symbols that only libbrcmGLESv2 provides.  With
# --no-copy-dt-needed-entries the link then fails ("undefined reference to
# khrn_cache_init"), so the dependent library goes first.
define VC_USERLAND_FIX_PC_ORDER
	for pc in $(TARGET_DIR)/opt/vc/lib/pkgconfig/brcmegl.pc \
		$(TARGET_DIR)/opt/vc/lib/pkgconfig/brcmglesv2.pc; do \
		[ -f "$$pc" ] && sed -i 's/-lbrcmEGL -lbrcmGLESv2/-lbrcmGLESv2 -lbrcmEGL -lbrcmGLESv2/' "$$pc" || true; \
	done
	for pc in $(STAGING_DIR)/opt/vc/lib/pkgconfig/brcmegl.pc \
		$(STAGING_DIR)/opt/vc/lib/pkgconfig/brcmglesv2.pc; do \
		[ -f "$$pc" ] && sed -i 's/-lbrcmEGL -lbrcmGLESv2/-lbrcmGLESv2 -lbrcmEGL -lbrcmGLESv2/' "$$pc" || true; \
	done
endef
VC_USERLAND_POST_INSTALL_TARGET_HOOKS += VC_USERLAND_FIX_PC_ORDER
VC_USERLAND_POST_INSTALL_STAGING_HOOKS += VC_USERLAND_FIX_PC_ORDER

# EmulationStation's FindOpenGLES2 looks for the pkg-config names "glesv2"
# (and the EGL one), which userland does not provide - it calls them
# brcmglesv2/brcmegl.  Aliases in the staging pkg-config directory make the
# legacy GLES the one that is found, instead of Mesa's.
define VC_USERLAND_PC_ALIASES
	cd $(STAGING_DIR)/opt/vc/lib/pkgconfig && \
		ln -sf brcmglesv2.pc glesv2.pc && ln -sf brcmegl.pc egl.pc
endef
VC_USERLAND_POST_INSTALL_STAGING_HOOKS += VC_USERLAND_PC_ALIASES

define VC_USERLAND_REMOVE_APPS
	rm -rf $(TARGET_DIR)/opt/vc/bin
	rm -rf $(TARGET_DIR)/opt/vc/share
	rm -rf $(TARGET_DIR)/opt/vc/src
	rm -rf $(TARGET_DIR)/opt/vc/lib/plugins
endef
VC_USERLAND_POST_INSTALL_TARGET_HOOKS += VC_USERLAND_REMOVE_APPS

$(eval $(cmake-package))
