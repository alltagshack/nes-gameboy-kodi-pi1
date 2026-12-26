################################################################################
#
# ffmpeg40 - ffmpeg 4.0 for Kodi 18, next to the tree's ffmpeg 6.1
#
################################################################################
#
# The tree has ffmpeg 6.1, which VLC and others use.  Kodi 18 needs the 4.0
# API, so this package installs a second copy under /opt/ffmpeg40: the library
# sonames differ (avcodec 58 vs. 60), so both can live in one image, and the
# prefix keeps their pkg-config files apart.
#
# It is written like Buildroot's own ffmpeg package (custom configure command,
# since ffmpeg brings its own configure), only with the options Kodi needs.

FFMPEG40_VERSION = 4.0.6
FFMPEG40_SOURCE = ffmpeg-$(FFMPEG40_VERSION).tar.xz
FFMPEG40_SITE = https://ffmpeg.org/releases
FFMPEG40_INSTALL_STAGING = YES
FFMPEG40_LICENSE = GPL-2.0+
FFMPEG40_LICENSE_FILES = COPYING.GPLv2
FFMPEG40_DEPENDENCIES = host-pkgconf

FFMPEG40_CONF_OPTS = \
	--prefix=/opt/ffmpeg40 \
	--enable-shared \
	--disable-static \
	--disable-programs \
	--disable-doc \
	--enable-avcodec \
	--enable-avformat \
	--enable-avfilter \
	--enable-swscale \
	--enable-swresample \
	--enable-postproc \
	--enable-gpl \
	--enable-pthreads \
	--enable-optimizations \
	--enable-armv6 \
	--enable-vfp \
	--disable-neon \
	--cpu=arm1176jzf-s \
	--disable-debug \
	--disable-stripping \
	--disable-decoder=mlp \
	--disable-decoder=truehd
# mlp/truehd bring mlpdsp_armv5te.S, whose numeric local labels modern binutils
# reject ("garbage following instruction -- bne 01b").  Kodi 18 does not need
# either decoder, so they go instead of the whole ARM assembly.

define FFMPEG40_CONFIGURE_CMDS
	(cd $(@D) && rm -rf config.cache && \
	$(TARGET_CONFIGURE_OPTS) \
	$(TARGET_CONFIGURE_ARGS) \
	./configure \
		--enable-cross-compile \
		--cross-prefix=$(TARGET_CROSS) \
		--sysroot=$(STAGING_DIR) \
		--host-cc="$(HOSTCC)" \
		--arch=$(BR2_ARCH) \
		--target-os="linux" \
		--disable-stripping \
		--pkg-config="$(PKG_CONFIG_HOST_BINARY)" \
		$(FFMPEG40_CONF_OPTS))
endef

define FFMPEG40_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D)
endef

define FFMPEG40_INSTALL_STAGING_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D) DESTDIR=$(STAGING_DIR) install
endef

define FFMPEG40_INSTALL_TARGET_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D) DESTDIR=$(TARGET_DIR) install
endef

$(eval $(generic-package))
