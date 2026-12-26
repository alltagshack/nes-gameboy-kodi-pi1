################################################################################
#
# retroarch-joypad-autoconfig
#
################################################################################

RETROARCH_JOYPAD_AUTOCONFIG_VERSION = 3579625fa24e61c86c48d03de9d5f9fd7b323a16
RETROARCH_JOYPAD_AUTOCONFIG_SITE = https://github.com/libretro/retroarch-joypad-autoconfig.git
RETROARCH_JOYPAD_AUTOCONFIG_SITE_METHOD = git
RETROARCH_JOYPAD_AUTOCONFIG_LICENSE = MIT
RETROARCH_JOYPAD_AUTOCONFIG_LICENSE_FILES = COPYING

# Profil-Ordner entsprechen dem aktiven Joypad-Treiber (hier "linuxraw",
# Verzeichnis joypads/<treiber>/), daneben flach udev+linuxraw (gleiche
# Button-Nummerierung, groessere Trefferquote bei Namen-Match).
define RETROARCH_JOYPAD_AUTOCONFIG_INSTALL_TARGET_CMDS
	$(INSTALL) -d $(TARGET_DIR)/usr/share/retroarch/joypads/linuxraw
	$(INSTALL) -m 0644 $(@D)/linuxraw/*.cfg \
		$(TARGET_DIR)/usr/share/retroarch/joypads/linuxraw/
	$(INSTALL) -m 0644 $(@D)/udev/*.cfg \
		$(TARGET_DIR)/usr/share/retroarch/joypads/
	$(INSTALL) -m 0644 $(@D)/linuxraw/*.cfg \
		$(TARGET_DIR)/usr/share/retroarch/joypads/
endef

$(eval $(generic-package))
