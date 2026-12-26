################################################################################
#
# retroarch
#
################################################################################

RETROARCH_VERSION = 8b4b3bfcc4c1a871de5cbd078cf8fa053f8e47bb
RETROARCH_SITE = https://github.com/libretro/RetroArch.git
RETROARCH_SITE_METHOD = git
RETROARCH_GIT_SUBMODULES = YES
RETROARCH_LICENSE = GPL-3.0+
RETROARCH_LICENSE_FILES = COPYING

RETROARCH_DEPENDENCIES = sdl2 alsa-lib zlib vc-userland

RETROARCH_CONF_OPTS = \
	--disable-qt \
	--disable-oss \
	--disable-pulse \
	--disable-udev \
	--disable-libusb \
	--disable-discord \
	--disable-ssl \
	--enable-alsa \
	--enable-sdl2 \
	--enable-opengles \
	--enable-egl \
	--disable-kms \
	--enable-videocore \
	--enable-dispmanx \
	--disable-modeline \
	--disable-vulkan \
	--disable-wayland \
	--disable-x11 \
	--disable-ffmpeg \
	--disable-freetype

ifeq ($(BR2_PACKAGE_RETROARCH_OZONE),y)
RETROARCH_CONF_OPTS += --enable-ozone
endif

ifeq ($(BR2_PACKAGE_RETROARCH_RGUI),y)
RETROARCH_CONF_OPTS += --enable-rgui
endif

ifeq ($(BR2_PACKAGE_RETROARCH_XMB),y)
RETROARCH_CONF_OPTS += --enable-xmb
endif

define RETROARCH_CONFIGURE_CMDS
	cd $(@D) && \
		PKG_CONFIG_PATH="$(HOST_DIR)/$(GNU_TARGET_NAME)/sysroot/opt/vc/lib/pkgconfig:$(HOST_DIR)/$(GNU_TARGET_NAME)/sysroot/usr/lib/pkgconfig" \
		PKG_CONFIG_LIBDIR="$(HOST_DIR)/$(GNU_TARGET_NAME)/sysroot/opt/vc/lib/pkgconfig:$(HOST_DIR)/$(GNU_TARGET_NAME)/sysroot/usr/lib/pkgconfig" \
		PKG_CONFIG_SYSROOT_DIR="$(HOST_DIR)/$(GNU_TARGET_NAME)/sysroot" \
		CFLAGS="$(TARGET_CFLAGS) -I$(STAGING_DIR)/opt/vc/include -I$(STAGING_DIR)/opt/vc/include/interface/vcos/pthreads -I$(STAGING_DIR)/opt/vc/include/interface/vmcs_host/linux --sysroot=$(HOST_DIR)/$(GNU_TARGET_NAME)/sysroot" \
		CXXFLAGS="$(TARGET_CXXFLAGS) -I$(STAGING_DIR)/opt/vc/include -I$(STAGING_DIR)/opt/vc/include/interface/vcos/pthreads -I$(STAGING_DIR)/opt/vc/include/interface/vmcs_host/linux --sysroot=$(HOST_DIR)/$(GNU_TARGET_NAME)/sysroot" \
		LDFLAGS="$(TARGET_LDFLAGS) -L$(STAGING_DIR)/opt/vc/lib -Wl,-rpath-link,$(STAGING_DIR)/opt/vc/lib --sysroot=$(HOST_DIR)/$(GNU_TARGET_NAME)/sysroot" \
		CC="$(TARGET_CC)" CXX="$(TARGET_CXX)" AR="$(TARGET_AR)" \
		./configure \
		--host="$(GNU_TARGET_NAME)" \
		--prefix="/usr" \
		--sysconfdir="/etc" \
		$(RETROARCH_CONF_OPTS) && \
		sed -i 's|-I/usr/include|-I$(HOST_DIR)/$(GNU_TARGET_NAME)/sysroot/usr/include|g; s|-L/usr/lib|-L$(HOST_DIR)/$(GNU_TARGET_NAME)/sysroot/usr/lib|g; s|^EGL_LIBS = \(.*\)|EGL_LIBS = \1 -lvchostif|' config.mk
endef

define RETROARCH_BUILD_CMDS
	$(MAKE) -C $(@D)
endef

define RETROARCH_INSTALL_TARGET_CMDS
	$(MAKE) -C $(@D) install DESTDIR="$(TARGET_DIR)"
endef

$(eval $(generic-package))
