################################################################################
#
# kodi18 - Kodi 18.9 (Leia) for the Raspberry Pi
#
################################################################################
#
# Kodi 21 (Buildroot's own package) dropped the Raspberry Pi platform.  Kodi
# 18 still has it (cmake/platform/linux/rbpi.cmake), which is the only way to
# reach the VideoCore H.264 decoder via MMAL, and it renders through
# DispmanX - the legacy display stack this image is built on.
#
# It needs the ffmpeg 4.0 API, hence the separate ffmpeg40 package.

KODI18_VERSION = 18.9-Leia
KODI18_SITE = $(call github,xbmc,xbmc,$(KODI18_VERSION))
KODI18_LICENSE = GPL-2.0
KODI18_LICENSE_FILES = LICENSE.md
KODI18_INSTALL_STAGING = YES
# Kodi recommends an out-of-source build.
KODI18_SUPPORTS_IN_SOURCE_BUILD = NO

KODI18_DEPENDENCIES = \
	alsa-lib \
	expat \
	ffmpeg40 \
	flatbuffers \
	fmt \
	fmt5 \
	fstrcmp \
	fontconfig \
	freetype \
	giflib \
	host-gawk \
	host-giflib \
	host-libjpeg \
	host-libpng \
	host-lzo \
	host-gettext \
	host-gperf \
	host-python3 \
	jpeg \
	libass \
	libcdio \
	crossguid-legacy \
	libcurl \
	libdvdnav \
	libdvdread \
	libfribidi \
	libinput \
	libplist \
	libpng \
	libxkbcommon \
	libxml2 \
	libxslt \
	lzo \
	openssl \
	pcre \
	rapidjson \
	sqlite \
	taglib-legacy \
	taglib \
	tinyxml \
	vc-userland \
	zlib

# GLES/EGL come from userland (/opt/vc): Kodi's rbpi platform asks pkg-config
# for brcmglesv2/brcmegl, which Buildroot's default PKG_CONFIG_LIBDIR does not
# know about.
KODI18_CONF_ENV = \
	PKG_CONFIG_LIBDIR="$(STAGING_DIR)/opt/vc/lib/pkgconfig:$(STAGING_DIR)/usr/lib/pkgconfig:$(STAGING_DIR)/usr/share/pkgconfig"

KODI18_CONF_OPTS = \
	-DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
	-DWITH_TEXTUREPACKER=$(HOST_DIR) \
	-DOPENGLES3_INCLUDE_DIR= \
	-DFMT_INCLUDE_DIR=$(STAGING_DIR)/opt/fmt5/include \
	-DFMT_LIBRARY_RELEASE=$(STAGING_DIR)/opt/fmt5/lib/libfmt.so \
	-DCMAKE_CXX_FLAGS="$(TARGET_CXXFLAGS) -include cstdint" \
	-DTAGLIB_INCLUDE_DIR=$(STAGING_DIR)/opt/taglib1/include \
	-DTAGLIB_LIBRARY_RELEASE=$(STAGING_DIR)/opt/taglib1/lib/libtag.so \
	-DWITH_JSONSCHEMABUILDER=$(HOST_DIR) \
	-DOPENGLES_INCLUDE_DIR=$(STAGING_DIR)/opt/vc/include \
	-DOPENGLES_gl_LIBRARY=$(STAGING_DIR)/opt/vc/lib/libbrcmGLESv2.so \
	-DCORE_PLATFORM_NAME=rbpi \
	-DAPP_RENDER_SYSTEM=gles \
	-DENABLE_INTERNAL_FFMPEG=OFF \
	-DFFMPEG_PATH=$(STAGING_DIR)/opt/ffmpeg40 \
	-DFFMPEG_LIBPOSTPROC=$(STAGING_DIR)/opt/ffmpeg40/lib/libpostproc.so \
	-DENABLE_INTERNAL_CROSSGUID=OFF \
	-DENABLE_OPTICAL=OFF \
	-DENABLE_LIRCCLIENT=OFF \
	-DENABLE_DVDCSS=OFF \
	-DENABLE_AIRTUNES=OFF \
	-DENABLE_UPNP=OFF \
	-DENABLE_ALSA=ON \
	-DENABLE_PYTHON=OFF \
	-DENABLE_PULSEAUDIO=OFF \
	-DENABLE_DBUS=OFF \
	-DENABLE_AVAHI=OFF \
	-DENABLE_NFS=OFF \
	-DENABLE_SMBCLIENT=OFF \
	-DENABLE_MICROHTTPD=OFF \
	-DENABLE_WEBSERVER=OFF \
	-DENABLE_SSH=OFF \
	-DENABLE_DEBUGFISSION=OFF \
	-DENABLE_TESTING=OFF \
	-DENABLE_DOXYGEN=OFF

# Kodi 18 only uses the system libdvdread/libdvdnav in a "depends" build; in
# a plain cross build it always builds (and downloads) its own.  Both libraries
# are Buildroot packages here, so take the system branch - the internal
# download URLs are not reachable from this build anyway.
define KODI18_USE_SYSTEM_DVD
	sed -i 's|^if(KODI_DEPENDSBUILD)|if(TRUE)|' $(@D)/cmake/modules/FindLibDvd.cmake
	grep -q '^if(TRUE)' $(@D)/cmake/modules/FindLibDvd.cmake || { echo "dvd patch did not apply"; exit 1; }
endef
KODI18_PRE_CONFIGURE_HOOKS += KODI18_USE_SYSTEM_DVD

# libcurl moved the CURLPROXY_* constants from an enum to plain long macros, so
# Kodi 18's proxyType2CUrlProxyType[] array no longer converts implicitly.
define KODI18_LIBCURL_CASTS
	sed -i 's|^\(  \)\(CURLPROXY_[A-Z0-9_]*\),\(.*\)|\1(curl_proxytype)\2,\3|' $(@D)/xbmc/filesystem/CurlFile.cpp
endef
KODI18_PRE_CONFIGURE_HOOKS += KODI18_LIBCURL_CASTS

# flatbuffers now declares FlatBufferBuilder as a typedef, so the forward
# declaration "class FlatBufferBuilder;" is an error.
define KODI18_FLATBUFFERS_FWD
	sed -i 's|^  class FlatBufferBuilder;|  // class FlatBufferBuilder; - it is a typedef now|' $(@D)/xbmc/cores/RetroPlayer/savestates/SavestateFlatBuffer.h
endef
KODI18_PRE_CONFIGURE_HOOKS += KODI18_FLATBUFFERS_FWD

# Kodi calls vc_tv_hdmi_power_on_explicit_new() on every window/resolution
# setup, even when the firmware is already in exactly that HDMI mode.  That
# mode set triggers the known DispmanX snapshot failure (fbcp-ili9341 exits on
# the first failed vc_dispmanx_snapshot(), leaving the SPI panel frozen while
# Kodi is visible on HDMI).  Keep the existing mode when it already matches.
define KODI18_KEEP_HDMI_MODE
	if grep -q hdmiModeAlreadySet $(@D)/xbmc/windowing/rpi/RPIUtils.cpp; then :; else sed -i 's#^\(  RENDER_STEREO_MODE stereo_mode = .*\)$$#\1\n  bool hdmiModeAlreadySet = false;\n  if(GETFLAGS_GROUP(res.dwFlags) != 0 \&\& GETFLAGS_MODE(res.dwFlags) != 0)\n  {\n    TV_DISPLAY_STATE_T tv_state;\n    memset(\&tv_state, 0, sizeof(TV_DISPLAY_STATE_T));\n    m_DllBcmHost->vc_tv_get_display_state(\&tv_state);\n    if ((tv_state.state \& (VC_HDMI_HDMI | VC_HDMI_DVI)) != 0 \&\&\n        (int)GETFLAGS_GROUP(res.dwFlags) == tv_state.display.hdmi.group \&\&\n        (int)GETFLAGS_MODE(res.dwFlags) == tv_state.display.hdmi.mode \&\&\n        stereo_mode != RENDER_STEREO_MODE_SPLIT_HORIZONTAL \&\&\n        stereo_mode != RENDER_STEREO_MODE_SPLIT_VERTICAL)\n    {\n      CLog::Log(LOGDEBUG, "EGL keeping existing HDMI mode (%d,%d)", (int)GETFLAGS_GROUP(res.dwFlags), (int)GETFLAGS_MODE(res.dwFlags));\n      hdmiModeAlreadySet = true;\n      m_desktopRes = res;\n    }\n  }#' $(@D)/xbmc/windowing/rpi/RPIUtils.cpp; sed -i 's#^  if(GETFLAGS_GROUP(res.dwFlags) \&\& GETFLAGS_MODE(res.dwFlags))$$#  if(!hdmiModeAlreadySet \&\& GETFLAGS_GROUP(res.dwFlags) \&\& GETFLAGS_MODE(res.dwFlags))#' $(@D)/xbmc/windowing/rpi/RPIUtils.cpp; fi
	grep -q hdmiModeAlreadySet $(@D)/xbmc/windowing/rpi/RPIUtils.cpp || { echo "keep-HDMI-mode patch did not apply"; exit 1; }
endef
KODI18_PRE_CONFIGURE_HOOKS += KODI18_KEEP_HDMI_MODE

# Kodi's log lives in /var/log - a symlink to /tmp, i.e. tmpfs.  Kodi's log is
# by far the biggest writer of a session, and in RAM it never touches the SD
# card.  The RPi defaults file sets the audio
# device to PI:HDMI; default to the HiFiBerry via ALSA:default instead
# (batocera-kodi overrides this per boot when the HDMI display advertises
# audio support).
define KODI18_LOG_AND_AUDIO_DEFAULT
	if grep -q 'CLog::Init("/var/log/")' $(@D)/xbmc/Application.cpp; then :; else \
		sed -i 's|CLog::Init(CSpecialProtocol::TranslatePath("special://logpath").c_str())|CLog::Init("/var/log/")|' $(@D)/xbmc/Application.cpp; \
		sed -i 's|CLog::Init("/roms/")|CLog::Init("/var/log/")|' $(@D)/xbmc/Application.cpp; \
		sed -i 's|<default>PI:HDMI</default>|<default>ALSA:default</default>|' $(@D)/system/settings/rbp.xml; \
	fi
	grep -q 'CLog::Init("/var/log/")' $(@D)/xbmc/Application.cpp || { echo "Kodi log path patch did not apply"; exit 1; }
	grep -q '<default>ALSA:default</default>' $(@D)/system/settings/rbp.xml || { echo "Kodi audio default patch did not apply"; exit 1; }
endef
KODI18_PRE_CONFIGURE_HOOKS += KODI18_LOG_AND_AUDIO_DEFAULT

# The custom ATmega32u4 keyboard has no NumLock key, so xkbcommon always
# reports the navigation keysyms for its keypad keys (KP_Insert, KP_End,
# KP_Down, ...) instead of KP_0..KP_9.  Kodi 18's xkbMap only knows the
# NumLock-on symbols, so those presses became XBMCK_UNKNOWN and never
# reached userdata/keymaps/keyboard.xml (numpadzero, numpadtwo, ...).
# Map the NumLock-off keysyms to the same XBMCK_KP* codes as their
# NumLock-on counterparts.
define KODI18_KPAD_WITHOUT_NUMLOCK
	if grep -q 'XKB_KEY_KP_Insert, XBMCK_KP0' $(@D)/xbmc/platform/linux/input/LibInputKeyboard.cpp; then :; else \
		sed -i 's|^  { XKB_KEY_KP_Equal, XBMCK_KP_EQUALS },$$|&\n\n  // Numeric keypad with NumLock off (navigation keysyms)\n  { XKB_KEY_KP_Insert, XBMCK_KP0 },\n  { XKB_KEY_KP_End, XBMCK_KP1 },\n  { XKB_KEY_KP_Down, XBMCK_KP2 },\n  { XKB_KEY_KP_Next, XBMCK_KP3 },\n  { XKB_KEY_KP_Left, XBMCK_KP4 },\n  { XKB_KEY_KP_Begin, XBMCK_KP5 },\n  { XKB_KEY_KP_Right, XBMCK_KP6 },\n  { XKB_KEY_KP_Home, XBMCK_KP7 },\n  { XKB_KEY_KP_Up, XBMCK_KP8 },\n  { XKB_KEY_KP_Prior, XBMCK_KP9 },\n  { XKB_KEY_KP_Delete, XBMCK_KP_PERIOD },|' $(@D)/xbmc/platform/linux/input/LibInputKeyboard.cpp; \
	fi
	grep -q 'XKB_KEY_KP_Insert, XBMCK_KP0' $(@D)/xbmc/platform/linux/input/LibInputKeyboard.cpp || { echo "keypad-without-numlock patch did not apply"; exit 1; }
endef
KODI18_PRE_CONFIGURE_HOOKS += KODI18_KPAD_WITHOUT_NUMLOCK

# Directory this .mk lives in, frozen while the file is read - MAKEFILE_LIST
# keeps growing afterwards.  The helper script below ships next to this .mk and
# build.sh syncs the whole package directory into buildroot/package/.
KODI18_HELPER_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

# Software decoded frames could not be presented on the Pi: Kodi 18 registers
# only the MMAL renderer here, and that one dynamic_casts every picture buffer
# to CMMALBuffer and dereferences it (assert() is compiled out).  A frame the
# VideoCore decoder rejects - Theora, as in out.ogv - is decoded by FFmpeg and
# arrives as a plain CVideoBuffer, so Kodi died with SIGSEGV in
# CVideoBuffer::Acquire() before the first frame was shown.
# The script builds the GLES renderer for rbpi, registers it as the "default"
# fallback and makes the MMAL renderer decline what it cannot show.  It runs on
# every configure, is idempotent and fails loudly if a change did not land.
define KODI18_MMAL_SOFTWARE_RENDERER
	$(KODI18_HELPER_DIR)/mmal-software-renderer.sh $(@D)
endef
KODI18_PRE_CONFIGURE_HOOKS += KODI18_MMAL_SOFTWARE_RENDERER



# Kodi 18's own host tools: the texture packer and the JSON schema builder
# belong to the Kodi version (21's versions would produce incompatible output).
# They are compiled directly instead of through CMake: their CMakeLists expect
# Kodi's tools/depends environment (CMAKE_SOURCE_DIR overrides, find_package
# modules) which does not exist in a Buildroot build, and the source list is
# short and fixed.
KODI18_HOST_TOOLS_DEPS = host-giflib host-libjpeg host-libpng host-lzo

TP = $(@D)/tools/depends/native/TexturePacker

define KODI18_BUILD_HOST_TOOLS
	$(HOSTCXX) -O2 -std=c++11 -o $(@D)/texturepacker \
		$(TP)/src/md5.cpp $(TP)/src/DecoderManager.cpp \
		$(TP)/src/TexturePacker.cpp $(TP)/src/XBTFWriter.cpp \
		$(TP)/src/decoder/GIFDecoder.cpp $(TP)/src/decoder/GifHelper.cpp \
		$(TP)/src/decoder/JPGDecoder.cpp $(TP)/src/decoder/PNGDecoder.cpp \
		$(@D)/xbmc/guilib/XBTF.cpp \
		-DTARGET_POSIX -DTARGET_LINUX -D_LINUX \
		-I$(TP)/src -I$(TP)/src/decoder \
		-I$(@D)/xbmc -I$(@D)/xbmc/guilib -I$(@D)/xbmc/linux \
		-I$(HOST_DIR)/include \
		-L$(HOST_DIR)/lib -Wl,-rpath,$(HOST_DIR)/lib \
		-llzo2 -lpng -lgif -ljpeg
	$(INSTALL) -D -m 0755 $(@D)/texturepacker $(HOST_DIR)/bin/texturepacker
	ln -sf texturepacker $(HOST_DIR)/bin/TexturePacker
	$(HOSTCXX) -O2 -std=c++11 -o $(@D)/jsb \
		$(@D)/tools/depends/native/JsonSchemaBuilder/src/JsonSchemaBuilder.cpp
	$(INSTALL) -D -m 0755 $(@D)/jsb $(HOST_DIR)/bin/JsonSchemaBuilder
endef
KODI18_PRE_CONFIGURE_HOOKS += KODI18_BUILD_HOST_TOOLS

$(eval $(cmake-package))
