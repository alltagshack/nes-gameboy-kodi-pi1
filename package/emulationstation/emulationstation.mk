################################################################################
#
# emulationstation
#
################################################################################

EMULATIONSTATION_VERSION = 3f8b2098fb1403b7f83cc56c4a87caf02dce715c
EMULATIONSTATION_SITE = https://github.com/ROCKNIX/emulationstation-next.git
EMULATIONSTATION_SITE_METHOD = git
EMULATIONSTATION_GIT_SUBMODULES = YES
EMULATIONSTATION_LICENSE = MIT
EMULATIONSTATION_LICENSE_FILES = LICENSE.md
EMULATIONSTATION_STRIP_TARGETS = YES

EMULATIONSTATION_DEPENDENCIES = \
	sdl2 \
	sdl2_mixer \
	alsa-lib \
	freetype \
	libfreeimage \
	rapidjson \
	libcurl \
	zlib \
	vc-userland \
	vlc

# GLES2 comes from userland (/opt/vc) on the legacy stack, not from Mesa:
# only one GLES implementation may be in the process, and the SDL2 RPI video
# driver creates its context through userland EGL.
EMULATIONSTATION_CONF_ENV = \
	PKG_CONFIG_PATH="$(STAGING_DIR)/opt/vc/lib/pkgconfig"

EMULATIONSTATION_CONF_OPTS = \
	-DGLES2=ON \
	-DHINT_GLES_INCDIR=$(STAGING_DIR)/opt/vc/include \
	-DHINT_GLES_LIBDIR=$(STAGING_DIR)/opt/vc/lib \
	-DCMAKE_EXE_LINKER_FLAGS="-L$(STAGING_DIR)/opt/vc/lib -Wl,--allow-shlib-undefined" \
	-DCMAKE_INSTALL_PREFIX=/usr \
	-DCMAKE_BUILD_TYPE=Release

# Without a theme, TextListComponent uses black selector colors which are
# invisible on the black background. Make the selection visible.
define EMULATIONSTATION_FIX_SELECTOR_COLORS
	$(SED) 's/mSelectorColor = 0x000000FF;/mSelectorColor = 0x1B4F9FFF;/' \
		$(@D)/es-core/src/components/TextListComponent.h
	$(SED) 's/mSelectorColorEnd = 0x000000FF;/mSelectorColorEnd = 0x2E6EF4FF;/' \
		$(@D)/es-core/src/components/TextListComponent.h
	$(SED) 's/mSelectedColor = 0;/mSelectedColor = 0xFFFFFFFF;/' \
		$(@D)/es-core/src/components/TextListComponent.h
endef
EMULATIONSTATION_POST_PATCH_HOOKS += EMULATIONSTATION_FIX_SELECTOR_COLORS

# No theme ships with the image, so all theme-based UI sounds resolve to
# nothing. Fall back to the bundled checksound.ogg so GUI sound effects
# are audible, and enlarge the SDL_mixer buffer to avoid ALSA underruns.
define EMULATIONSTATION_FIX_UI_SOUNDS
	$(SED) 's|return get("");|return get(":/checksound.ogg");|' \
		$(@D)/es-core/src/Sound.cpp
	$(SED) 's|mScrollSound = "";|mScrollSound = ":/checksound.ogg";|' \
		$(@D)/es-core/src/components/CarouselComponent.cpp
	$(SED) 's|Mix_OpenAudio(44100, MIX_DEFAULT_FORMAT, 2, 4096)|Mix_OpenAudio(48000, MIX_DEFAULT_FORMAT, 2, 8192)|' \
		$(@D)/es-core/src/AudioManager.cpp
endef
EMULATIONSTATION_POST_PATCH_HOOKS += EMULATIONSTATION_FIX_UI_SOUNDS

# HideWindow must be true on X86 too: only then does ES call Renderer::deinit
# -> SDL_Quit() before launching a game, releasing the display so RetroArch
# can open its own DispmanX/EGL context (otherwise RA dies with
# SIGABRT/SIGSEGV).
# Also: sounds on by default, keyboard mapping fallback when es_input.cfg
# could not be loaded.
define EMULATIONSTATION_FIX_LAUNCH_INPUT
	$(SED) 's|mBoolMap\["HideWindow"\] = false;|mBoolMap["HideWindow"] = true;|' \
		$(@D)/es-core/src/Settings.cpp
	$(SED) 's|mBoolMap\["EnableSounds"\] = false;|mBoolMap["EnableSounds"] = true;|' \
		$(@D)/es-core/src/Settings.cpp
	$(SED) '/loadInputConfig(mKeyboardInputConfig);/a\\tif (!mKeyboardInputConfig->isConfigured()) loadDefaultKBConfig();' \
		$(@D)/es-core/src/InputManager.cpp
endef
EMULATIONSTATION_POST_PATCH_HOOKS += EMULATIONSTATION_FIX_LAUNCH_INPUT

define EMULATIONSTATION_INSTALL_RESOURCES
	cp -r $(@D)/resources $(TARGET_DIR)/usr/bin/
endef
EMULATIONSTATION_POST_INSTALL_TARGET_HOOKS += EMULATIONSTATION_INSTALL_RESOURCES

$(eval $(cmake-package))
