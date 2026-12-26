#!/usr/bin/python3
# -*- coding: utf-8 -*-
"""
kodi-audio-device.py

Choose Kodi's audio output device for this boot and store it in
~/.kodi/userdata/guisettings.xml (setting audiooutput.audiodevice):

  * HDMI display connected and its EDID advertises PCM audio -> PI:HDMI
  * otherwise (monitor without audio, no monitor, EDID unavailable) -> the
    HiFiBerry DAC through the ALSA "default" PCM: ALSA:default (the pinned
    48 kHz /etc/asound.conf written by start-emulationstation).

Runs from batocera-kodi before every Kodi start, so the selected device follows
the connected monitor and no manual setting is needed.  Output goes to
/var/log/kodi.out.log.
"""

import os
import subprocess
import sys
import xml.etree.ElementTree as ET

CHECK_BIN = os.environ.get("HDMI_AUDIO_CHECK", "/usr/bin/hdmi-audio-supported")
CARDS_FILE = os.environ.get("ASOUND_CARDS", "/proc/asound/cards")


def hdmi_audio_supported():
    try:
        res = subprocess.run([CHECK_BIN], stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, timeout=5)
        detail = res.stdout.decode("utf-8", "replace").strip()
        return res.returncode == 0, detail or ("exit %d" % res.returncode)
    except Exception as e:                                # noqa: BLE001
        return False, "check failed: %s" % e


def dac_present():
    try:
        with open(CARDS_FILE, "r") as f:
            return "hifiberr" in f.read().lower()
    except OSError:
        return False


def update_guisettings(path, device):
    tree = None
    if os.path.exists(path):
        try:
            tree = ET.parse(path)
            if tree.getroot().tag == "settings":
                root = tree.getroot()
                if root.get("version") != "2":
                    # Kodi 18 writes version 2; keep an unusual file untouched.
                    print("kodi-audio-device: %s has unexpected version %r, "
                          "not modifying" % (path, root.get("version")),
                          file=sys.stderr)
                    return False
            else:
                tree = None
        except (ET.ParseError, OSError) as e:
            print("kodi-audio-device: cannot parse %s (%s), not modifying"
                  % (path, e), file=sys.stderr)
            return False
    if tree is None:
        root = ET.Element("settings", {"version": "2"})
        tree = ET.ElementTree(root)
    else:
        root = tree.getroot()

    setting = None
    for el in root.findall("setting"):
        if el.get("id") == "audiooutput.audiodevice":
            setting = el
            break
    if setting is None:
        setting = ET.SubElement(root, "setting",
                                {"id": "audiooutput.audiodevice",
                                 "default": "false"})
    else:
        setting.attrib.pop("default", None)
    setting.text = device

    tmp = path + ".tmp"
    tree.write(tmp, encoding="UTF-8", xml_declaration=True)
    os.replace(tmp, path)
    try:
        os.chmod(path, 0o666)
    except OSError:
        pass
    return True


def main():
    hdmi_ok, detail = hdmi_audio_supported()
    if hdmi_ok:
        device = "PI:HDMI"
        why = "HDMI display supports PCM audio (%s)" % detail
    elif dac_present():
        device = "ALSA:default"
        why = "no HDMI audio support, using HiFiBerry DAC (%s)" % detail
    else:
        device = "PI:HDMI"
        why = "no HDMI audio support and no HiFiBerry card, fallback (%s)" % detail

    home = os.environ.get("HOME", "/root")
    userdata = os.path.join(home, ".kodi", "userdata")
    os.makedirs(userdata, exist_ok=True)
    path = os.path.join(userdata, "guisettings.xml")
    ok = update_guisettings(path, device)
    print("kodi-audio-device: %s -> %s [%s]%s"
          % (device, path, why, "" if ok else " (NOT WRITTEN)"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
