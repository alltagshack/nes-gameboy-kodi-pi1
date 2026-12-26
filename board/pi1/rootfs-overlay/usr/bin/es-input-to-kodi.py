#!/usr/bin/python3
# -*- coding: utf-8 -*-
"""
es-input-to-kodi.py

Konvertiert EmulationStation's es_input.cfg nach Kodi:

  1) joystick-Block -> userdata/keymaps/joystick.xml
       semantische Aktion (ES "a") -> Kodi-Aktion (Select)
  2) joystick-Block -> userdata/keymaps/keyboard.xml
       SDL2-Keycode -> Kodi-Tastenname -> Aktion
  3) joystick-Block -> userdata/addon_data/peripheral.joystick/
                            resources/buttonmaps/xml/<provider>/<RootFileName>.xml
       *physischer* Button (ES id="3") -> Kodi-Buttonname (x)

Warum Punkt 3 existiert
-----------------------
Ohne Buttonmap liefert GetFeatures() nur die zwei MOTOR-Features aus
CDatabaseJoystickAPI; CAddonButtonMap::CreateLookupTable() wirft Motoren
unter "default: break" heraus, m_driverMap bleibt leer, IsEmpty() ist true
- und InputHandling.cpp:121 oeffnet dann "New controller detected".  Genau
das war das Symptom.  Fuer einen selbst gebauten Controller steht nichts in
Kodis Datenbank, deshalb wird die Datei aus es_input.cfg erzeugt.

Woran die Suche wirklich scheitert
-----------------------------------
CJustABunchOfFiles indexiert NICHT ueber den Dateinamen, sondern ueber den
Inhalt der Datei:

    typedef std::map<CDevice, CButtonMap*> ResourceMap;   // JustABunchOfFiles.h
    m_resources[*resource->Device()] = resource;          // aus der XML gelesen
    ... m_resources.find(deviceInfo);                     // vom Laufzeit-Geraet

Der Dateiname ist also nur beim ANLEGEN wichtig, nicht beim FINDEN.  Zaehlen
die acht Attribute von <device>, verglichen ueber CDevice::operator<() -
ALLE acht muessen exakt uebereinstimmen:

    Name() Provider() VendorID() ProductID()
    ButtonCount() HatCount() AxisCount() Index()

ZWEI Dinge mussten dazu stimmen, nicht nur die Zaehler:

(1) DER AKTIVE TREIBER IST "linux", NICHT "udev".
    kodi.log: 'Enabling joystick interface "linux"'
    Der Addon-Default fuer SETTING_LINUX_DRIVER ist Index 0 = LINUX.
    CJoystickInterfaceLinux::ScanForJoysticks() liest /dev/input/js*:

        ioctl(fd, JSIOCGVERSION,  &version);
        ioctl(fd, JSIOCGAXES,     &axes);
        ioctl(fd, JSIOCGBUTTONS,  &buttons);
        ioctl(fd, JSIOCGNAME(128), name);
        SetName(name); SetButtonCount(buttons); SetAxisCount(axes);

    Gesetzt werden NUR diese drei - nie SetVendorID/SetProductID
    (IsVidPidKnown() bleibt false -> KEINE vid/pid-Attribute) und nie
    SetHatCount (-> 0).  Damit ist der gesuchte Record:

        provider="linux", ohne vid/pid, hatcount=0, Zaehler aus js

(2) DER GERÄTENAME IST NICHT EINDEUTIG.
    Der Adafruit erzeugt ZWEI Knoten mit identischem Namen und identischer
    VID/PID: event0 (119 Buttons) und event1 (32 Buttons / 13 Achsen).
    Nach GUID waehlt "die erste Uebereinstimmung" event0 - und damit den
    falschen Knoten.  Nur der js-Knoten ist die Instanz, die Kodi nimmt.
    Deshalb ist probe_js()/find_js_devices() die PRIMAERQUELLE und die
    event-Knoten nur noch Absicherung fuer provider "udev".

Und (3) DAS CONTROLLER-PROFIL:
    GetAppearance() faellt, wenn <configuration> kein <appearance> traegt,
    auf "buttonMap.size() == 1" zurueck.  Steht in der Datei aber
    <controller id="game.controller.snes">, waehrend CDatabaseJoystickAPI
    immer "game.controller.default" beisteuert, ist die Groesse 2, der
    Fallback schlaegt fehl, controllerId wird "" und GetFeatures() findet
    nichts - Log: 'Buttonmap not found for peripheral.joystick/0'.
    Deshalb: <appearance id="game.controller.default"/> UND
    <controller id="game.controller.default">.

Zusaetzlich wird /var/log/kodi.log der VORIGEN Sitzung ausgewertet:
Kodi schreibt dorthin (CLog::Init-Patch im kodi18-Paket)
    Initialized joystick 0: "NAME", axes: 13, hats: 0, buttons: 32
und liefert damit Index und Zaehler von der Schnittstelle, die wirklich
aktiv ist.  trifft das, reicht genau eine Datei statt der Varianten.

Nur POSIX/Python3-Standardbibliothek, getestet mit mawk-freiem Lauf.
"""

import array
import errno
import fcntl
import glob
import os
import re
import struct
import sys
import xml.etree.ElementTree as ET

# ---------------------------------------------------------------- Kodi-Konstanten
KEY_MAX = 0x2FF                      # KEY_MAX im Kernel, Obergrenze des EV_KEY-Bitfeldes
ABS_MISC = 0x28                      # ABS_MISC == 40
EV_KEY, EV_ABS = 1, 3
NAME_MAX = 64                       # char name[64] im Kodi-Treiber

_IOC_READ, _IOC_WRITE = 2, 1


def _IOC(direction, type_, nr, size):
    return (direction << 30) | (size << 16) | (type_ << 8) | nr


def EVIOCGBIT(ev, size):
    return _IOC(_IOC_READ, ord('E'), 0x20 + ev, size)


def EVIOCGNAME(size):
    return _IOC(_IOC_READ, ord('E'), 0x06, size)


def EVIOCGABS(abs_code):
    # _IOR('E', 0x40 + abs, struct input_absinfo)  ->  NUR Lesen.
    # Hier stand vorher _IOC_READ|_IOC_WRITE.  Der Kernel prueft die
    # Richtung und liefert -ENOTTY; der Fehler wurde von
    # "except (IOError, OSError): continue" still geschluckt, deshalb war
    # Jede Achsenzahl 0, waehrend Kodi auf demselben Geraet 13 meldete
    # (Log: "Initialized joystick 0: ... axes: 13").  6 * int32 = 24 Byte
    # (value, minimum, maximum, fuzz, flat, resolution).
    return _IOC(_IOC_READ, ord('E'), 0x40 + abs_code, 24)


# ---------------------------------------------------------------- ES-Aktionen
def es_action(n):
    return {
        "a": "Select",
        "b": "Back",
        "x": "ContextMenu",
        "y": "Info",
        "up": "Up",
        "down": "Down",
        "left": "Left",
        "right": "Right",
        "start": "ActivateWindow(PlayerControls)",
        "select": "ActivateWindow(Home)",
        "leftshoulder": "ScrollUp",
        "rightshoulder": "ScrollDown",
        "lefttrigger": "VolumeDown",
        "righttrigger": "VolumeUp",
        "leftthumb": "Screenshot",
        "rightthumb": "ActivateWindow(ShutdownMenu)",
        "pageup": "PageUp",
        "pagedown": "PageDown",
    }.get(n)


def es_button(n):
    """ES-Aktion -> Kodi-Profil-Buttonname (game.controller.default)."""
    if n == "select":
        return "back"
    if n == "leftshoulder":
        return "leftbumper"
    if n == "rightshoulder":
        return "rightbumper"
    if n in ("a", "b", "x", "y", "up", "down", "left", "right", "start",
             "lefttrigger", "righttrigger", "leftthumb", "rightthumb"):
        return n
    return None


# ---------------------------------------------------------------- SDL2 -> Kodi
# Kodi-Namen aus xbmc/input/XBMC_keytable.cpp (Leia).  Achtung: der
# Haupt-Enter-Key heisst dort "return", der Ziffernblock-Enter "enter" -
# beide sind im KeyTable verschiedene sym-Werte.
SDL_KEY = {
    # Druck- und Navigationstasten
    8: "backspace", 9: "tab", 13: "return", 27: "escape", 32: "space",
    127: "delete",
    1073741897: "insert", 1073741898: "home", 1073741899: "pageup",
    1073741901: "end", 1073741902: "pagedown",
    1073741903: "right", 1073741904: "left",
    1073741905: "down", 1073741906: "up",
    # Sperren, Modifier, Druck/Pause, Menue, Netzschalter
    1073741881: "capslock", 1073741894: "printscreen",
    1073741895: "scrolllock", 1073741896: "pause",
    1073741907: "numlock", 1073741925: "menu", 1073741926: "power",
    1073742048: "leftctrl", 1073742049: "leftshift", 1073742050: "leftalt",
    1073742051: "leftwindows", 1073742052: "rightctrl",
    1073742053: "rightshift", 1073742055: "rightwindows",
    # Ziffernblock
    1073741908: "numpaddivide", 1073741909: "numpadtimes",
    1073741910: "numpadminus", 1073741911: "numpadplus",
    1073741912: "enter",
    1073741913: "numpadone", 1073741914: "numpadtwo",
    1073741915: "numpadthree", 1073741916: "numpadfour",
    1073741917: "numpadfive", 1073741918: "numpadsix",
    1073741919: "numpadseven", 1073741920: "numpadeight",
    1073741921: "numpadnine", 1073741922: "numpadzero",
    1073741923: "numpadperiod",
}
# F1..F12 (Scancodes 58..69) und F13..F15 (Scancode 104..106, Luecke
# dazwischen - ein durchgehender Bereich wuerde printscreen/scrolllock/
# pause ueberschreiben).  F16 und hoer - sowie rechte Alt-taste und
# KP_EQUALS, fuer die XBMC_keytable.cpp keinen Namen traegt - liefern
# None und werden als "kein Kodi-Tastenname" gemeldet.
SDL_KEY.update({1073741882 + i: "f%d" % (i + 1) for i in range(12)})
SDL_KEY.update({1073741928 + i: "f%d" % (i + 13) for i in range(3)})

DIGIT = ["zero", "one", "two", "three", "four",
         "five", "six", "seven", "eight", "nine"]

# Kodi-Namen aus xbmc/input/XBMC_keytable.cpp
CHAR = {
    33: "exclaim", 34: "doublequote", 35: "hash", 36: "dollar",
    37: "percent", 38: "ampersand", 39: "quote", 40: "leftbracket",
    41: "rightbracket", 42: "asterisk", 43: "plus", 44: "comma",
    45: "minus", 46: "period", 47: "forwardslash", 58: "colon",
    59: "semicolon", 60: "lessthan", 61: "equals", 62: "greaterthan",
    63: "questionmark", 64: "at", 91: "opensquarebracket",
    92: "backslash", 93: "closesquarebracket", 94: "caret",
    95: "underline", 96: "leftquote",
    123: "openbrace", 124: "pipe", 125: "closebrace", 126: "tilde",
}


def sdl_to_kodi_key(code):
    """SDL2-Keycode -> Kodi-Tastenname oder None (kein Name bekannt)."""
    if code in SDL_KEY:
        return SDL_KEY[code]
    if 33 <= code <= 126:
        c = chr(code)
        if c.isdigit():
            return DIGIT[int(c)]
        if c.isalpha():
            return c.lower()
        return CHAR.get(code)
    return None


def hat_direction(value):
    return {1: "up", 2: "right", 4: "down", 8: "left"}.get(value)


def parse_guid(guid):
    """SDL2-Joystick-GUID -> (bus, vendor, product, version) oder None.

    Aufbau little-endian, exakt wie SDL_GetJoystickGUIDInfo() in
    SDL_joystick.c (SDL 2.32):

        guid16[0]  16-bit bus
        guid16[1]  16-bit CRC16 des Geraetnamens   <-- NICHT vendor
        guid16[2]  16-bit vendor
        guid16[3]  16-bit null
        guid16[4]  16-bit product
        guid16[5]  16-bit null
        guid16[6]  16-bit version
        byte 14    Treiberkennung ('h' = HIDAPI, 'x' = XInput, ...)

    Achtung: Bytes 2-3 sind das CRC16, nicht die Vendor-ID - genau dort
    lag der Fehler.  Dass es stimmt, bestaetigt auch EmulationStation
    selbst: InputManager.cpp "Remove CRC-16 encoding from SDL2 2.26+ guids"
    loescht genau die Hex-Zeichen 4..7, also guid16[1].

    SDL trennt zwei Formen (die Abfrage hier entspricht der von SDL):
    nur wenn bus < 32 UND guid16[3]/guid16[5] null sind, stecken vendor
    und product an den erwarteten Stellen; sonst ist es die
    "unknown VID/PID form", bei der ab Byte 4 der Geraetename steht.
    """
    if not guid or len(guid) < 28:
        return None
    try:
        raw = bytes.fromhex(guid[:28])
    except ValueError:
        return None
    bus, _crc, vendor, z1, product, z2, version = struct.unpack("<7H", raw)
    if bus >= 32 or z1 != 0 or z2 != 0:
        # "unknown VID/PID form" - keine VID/PID in der GUID
        vendor = 0
        product = 0
    return bus, vendor, product, version


# ---------------------------------------------------------------- Kodi-Dateiname
def make_safe_url(s):
    """StringUtils::MakeSafeUrl: [A-Za-z0-9-._~] bleiben, sonst '_'."""
    return "".join(c if (c.isalnum() or c in "-._~") else "_" for c in s)


def root_file_name(name, vid, pid, buttons, hats, axes, index=0):
    """CStorageUtils::RootFileName()"""
    base = make_safe_url(name)[:50]
    if vid is not None and pid is not None:
        base += "_v%04X_p%04X" % (vid & 0xFFFF, pid & 0xFFFF)
    if buttons:
        base += "_%db" % buttons
    if hats:
        base += "_%dh" % hats
    if axes:
        base += "_%da" % axes
    if index:
        base += "_%d" % index
    return base


# ---------------------------------------------------------------- sysfs / evdev
def read_file(path):
    try:
        with open(path, "r") as f:
            return f.read().strip()
    except (IOError, OSError):
        return None


def test_bit(buf, i):
    byte = i // 8
    if byte >= len(buf):
        return False
    return bool(buf[byte] & (1 << (i % 8)))


def probe_device(event_path):
    """Liest Name/vid/pid/button/axis count so, wie es der udev-Treiber tut."""
    dev = os.path.join(event_path, "device")
    name = read_file(os.path.join(dev, "name"))
    if not name:
        return None

    bustype = read_file(os.path.join(dev, "id", "bustype"))
    vendor = read_file(os.path.join(dev, "id", "vendor"))
    product = read_file(os.path.join(dev, "id", "product"))

    node = "/dev/" + os.path.basename(event_path)
    if not os.path.exists(node):
        # /sys/class/input/eventN -> /dev/input/eventN
        node = os.path.join("/dev/input", os.path.basename(event_path))

    info = {"name": name, "node": node, "vid": None, "pid": None,
            "buttons": 0, "axes": 0, "hats": 0,
            "bus": None, "raw_vendor": None, "raw_product": None}

    def _hex(v):
        try:
            return int(v, 16)
        except (TypeError, ValueError):
            return None

    # Rohe Werte immer merken - sie werden fuer das GUID-Matching gebraucht.
    info["bus"] = _hex(bustype)
    info["raw_vendor"] = _hex(vendor)
    info["raw_product"] = _hex(product)

    # EVIOCGID: der Treiber liest vendor/product VOM EINGABE-GERAET SELBST
    # und setzt sie BEDINGUNGSLOS (JoystickUdev.cpp GetProperties):
    #     ioctl(fd, EVIOCGID, id);
    #     SetVendorID(strtol(hex(id[ID_VENDOR]), 16));
    # Ein Bus-Check waere hier falsch: fehlen vid/pid in der XML, obwohl
    # Kodi sie kennt, scheitert CDevice::operator< an genau diesem Feld.
    # Umgekehrt entscheidet spaeter IsVidPidKnown() == (vid != 0 || pid != 0),
    # ob ueberhaupt vid/pid-Attribute geschrieben werden.
    if vendor and product:
        info["vid"] = _hex(vendor)
        info["pid"] = _hex(product)

    try:
        fd = os.open(node, os.O_RDONLY | os.O_NONBLOCK)
    except OSError as e:
        info["error"] = "open %s: %s" % (node, e.strerror)
        return info

    try:
        # Name wie im Treiber: EVIOCGNAME (nur zur Bestaetigung)
        buf = array.array('b', bytes(NAME_MAX))
        try:
            fcntl.ioctl(fd, EVIOCGNAME(NAME_MAX), buf, True)
            kname = buf.tobytes().split(b'\0', 1)[0].decode('utf-8', 'replace')
            if kname:
                info["name"] = kname
        except (IOError, OSError):
            pass

        # Buttons: ALLE Bits 0..KEY_MAX-1, exakt wie im udev-Treiber
        # (JoystickUdev.cpp GetProperties):
        #     unsigned int buttons = 0;
        #     for (unsigned int i = 0; i < KEY_MAX; i++)
        #       if (test_bit(i, keybit)) m_button_bind[i] = buttons++;
        #     SetButtonCount(m_button_bind.size());
        # m_button_bind ist std::map<unsigned,unsigned>, size() ist damit
        # genau die Anzahl gesetzter Bits.
        #
        # VORHER wurden nur KEY_UP..KEY_DOWN (103..108) und
        # BTN_MISC..KEY_MAX-1 (256..766) gezaehlt.  Fehlten dabei Tasten
        # aus 0..102 oder 109..255 (ENTER, SPACE, NUMPAD, F11 ... - alles,
        # was eine 32u4-HID-Deskriptor ohne Weiteres melden kann), war
        # buttoncount um genau diese Anzahl zu klein und CDevice::operator<
        # scheiterte an diesem einen Feld.  Ergebnis: keine Buttonmap,
        # leere Feature-Liste, "New controller detected".
        keybuf = array.array('B', bytes((KEY_MAX + 8) // 8))
        fcntl.ioctl(fd, EVIOCGBIT(EV_KEY, len(keybuf)), keybuf, True)
        n = 0
        for i in range(0, KEY_MAX):
            if test_bit(keybuf, i):
                n += 1
        info["buttons"] = n

        # Axes: 0..ABS_MISC-1, nur wenn max > min (wie im Treiber)
        absbuf = array.array('B', bytes((64 + 8) // 8))
        fcntl.ioctl(fd, EVIOCGBIT(EV_ABS, len(absbuf)), absbuf, True)
        axes = 0
        for i in range(0, ABS_MISC):
            if not test_bit(absbuf, i):
                continue
            try:
                raw = array.array('b', bytes(24))
                fcntl.ioctl(fd, EVIOCGABS(i), raw, True)
                _val, minimum, maximum, _fuzz, _flat, _res = \
                    struct.unpack('6i', raw.tobytes())
            except (IOError, OSError, struct.error):
                continue
            if maximum > minimum:
                axes += 1
        info["axes"] = axes
    except (IOError, OSError) as e:
        info["error"] = "ioctl: %s" % e.strerror
    finally:
        os.close(fd)

    return info


def describe(info):
    return ("name=%r bus=%s vendor=%04x product=%04x buttons=%d axes=%d "
            "node=%s" % (info["name"],
                         "?" if info.get("bus") is None else "%04x" % info["bus"],
                         info.get("raw_vendor") or 0,
                         info.get("raw_product") or 0,
                         info["buttons"], info["axes"], info["node"]))


# ------------------------------------------------------- /dev/input/js*
# WICHTIG: die auf diesem Bild aktive Schnittstelle ist "linux", nicht
# "udev"  (kodi.log: 'Enabling joystick interface "linux"'  -  und der
# Addon-Default fuer SETTING_LINUX_DRIVER ist Index 0 = LINUX).
#
# CJoystickInterfaceLinux::ScanForJoysticks() liest deshalb NICHT
# /dev/input/event*, sondern /dev/input/js*:
#
#     ioctl(fd, JSIOCGVERSION,  &version);
#     ioctl(fd, JSIOCGAXES,     &axes);
#     ioctl(fd, JSIOCGBUTTONS,  &buttons);
#     ioctl(fd, JSIOCGNAME(128), name);
#     joystick->SetName(name);
#     joystick->SetButtonCount(buttons);
#     joystick->SetAxisCount(axes);
#
# Gesetzt werden NUR Name, Buttons und Axes - nie SetVendorID,
# SetProductID oder SetHatCount.  Der gesuchte <device>-Record ist damit
#     provider="linux",  KEINE vid/pid,  hatcount=0,  Zaehler aus js.
# Auf dem Gerät lautet er exakt:
#     <device name="Adafruit 32u4 Breakout" provider="linux"
#             buttoncount="32" axiscount="13">
# (Log: 'Initialized joystick 0: "Adafruit 32u4 Breakout", axes: 13,
#        hats: 0, buttons: 32')
#
# Zwei Geraete desselben Namens sind der Grund, warum das Uebernehmen der
# Event-Zaehler nicht reicht: der Adafruit erzeugt event0 (119 Buttons)
# UND event1 (32 Buttons / 13 Achsen).  Nach GUID waehlt der alte Code das
# erste - und damit das falsche.  Die js-Knoten sind die Instanz, die Kodi
# wirklich nimmt.
JS_NAME_MAX = 128


def _js(direction, nr, size):
    return _IOC(direction, ord('j'), nr, size)


def JSIOCGVERSION():
    return _js(_IOC_READ, 0x01, 4)          # _IOR('j', 0x01, __u32)


def JSIOCGAXES():
    return _js(_IOC_READ, 0x11, 1)          # _IOR('j', 0x11, __u8)


def JSIOCGBUTTONS():
    return _js(_IOC_READ, 0x12, 1)          # _IOR('j', 0x12, __u8)


def JSIOCGNAME(n):
    return _js(_IOC_READ, 0x13, n)          # _IOC(_IOC_READ, 'j', 0x13, n)


def probe_js(path):
    """Ein /dev/input/jsN, gelesen wie im Kodi-Treiber."""
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
    except OSError as e:
        return {"node": path, "error": "open %s: %s" % (path, e.strerror)}

    try:
        namebuf = array.array('b', bytes(JS_NAME_MAX))
        fcntl.ioctl(fd, JSIOCGNAME(JS_NAME_MAX), namebuf, True)
        name = namebuf.tobytes().split(b'\0', 1)[0].decode('utf-8', 'replace')

        cnt = array.array('B', bytes(1))
        fcntl.ioctl(fd, JSIOCGBUTTONS(), cnt, True)
        buttons = cnt[0]
        fcntl.ioctl(fd, JSIOCGAXES(), cnt, True)
        axes = cnt[0]

        ver = array.array('i', bytes(4))
        fcntl.ioctl(fd, JSIOCGVERSION(), ver, True)

        return {"node": path, "name": name, "buttons": buttons,
                "axes": axes, "version": ver[0]}
    except (IOError, OSError) as e:
        return {"node": path, "error": "ioctl %s: %s" % (path, e.strerror)}
    finally:
        os.close(fd)


def find_js_devices(es_name):
    """js-Knoten, deren Name zu ES's deviceName passt (exakt, dann Praefix).

    ES meldet den Namen via SDL_JoystickName(), der Treiber via
    JSIOCGNAME() - beides ist dieselbe Kernel-Bezeichnung, deshalb ist ein
    exakter Treffer die Regel.
    """
    nodes = []
    for path in sorted(glob.glob('/dev/input/js*')):
        info = probe_js(path)
        if info.get("error"):
            print("es-input-to-kodi: WARNING %s" % info["error"],
                  file=sys.stderr)
            continue
        if not info.get("name"):
            continue
        nodes.append(info)

    print("es-input-to-kodi: %d joystick node(s) visible:" % len(nodes))
    for n in nodes:
        print("es-input-to-kodi:   %s name=%r buttons=%d axes=%d"
              % (n["node"], n["name"], n["buttons"], n["axes"]))

    if not es_name:
        return []
    for info in nodes:
        if info["name"] == es_name:
            print("es-input-to-kodi: js matched by name: %s" % info["node"])
            return [i for i in nodes if i["name"] == es_name]
    for info in nodes:
        if (es_name.startswith(info["name"][:40]) or
                info["name"].startswith(es_name[:40])):
            print("es-input-to-kodi: js matched by name prefix: %s"
                  % info["node"])
            return [i for i in nodes
                    if es_name.startswith(i["name"][:40]) or
                    i["name"].startswith(es_name[:40])]
    return []


def find_device(es_name, guid=None):
    """Findet das Kernel-Geraet.

    Reihenfolge:
      1. SDL-GUID (bus/vendor/product) - die Werte sind dieselben, die
         Kodi spaeter per EVIOCGID liest; unabhaengig davon, wie ES den
         Namen meldet.  Aufbau siehe parse_guid().
      2. exakter Anzeigename (EVIOCGNAME == ES deviceName)
      3. Namenspraefix (gekuerzte Namen)

    Schritt 2 ist der wahrscheinlichere Treffer: EVIOCGNAME und
    SDL_JoystickName() lesen beide dieselbe Kernel-Bezeichnung.
    """
    candidates = []
    for path in sorted(glob.glob('/sys/class/input/event*')):
        try:
            info = probe_device(path)
        except Exception as e:                 # noqa: BLE001 - Loggen statt Absturz
            print("es-input-to-kodi: WARNING probe %s: %s" % (path, e),
                  file=sys.stderr)
            continue
        if info:
            candidates.append(info)

    print("es-input-to-kodi: %d input device(s) visible:" % len(candidates))
    for info in candidates:
        print("es-input-to-kodi:   %s" % describe(info))

    parsed = parse_guid(guid)
    if parsed:
        bus, vendor, product, _version = parsed
        print("es-input-to-kodi: looking for GUID bus=%04x vendor=%04x "
              "product=%04x" % (bus, vendor, product))
        for info in candidates:
            if (info.get("bus") == bus and
                    info.get("raw_vendor") == vendor and
                    info.get("raw_product") == product):
                print("es-input-to-kodi: matched by GUID: %s"
                      % describe(info))
                return info, candidates

    for info in candidates:
        if es_name and info["name"] == es_name:
            print("es-input-to-kodi: matched by name: %s" % describe(info))
            return info, candidates

    for info in candidates:
        if es_name and (info["name"].startswith(es_name[:40]) or
                        es_name.startswith(info["name"][:40])):
            print("es-input-to-kodi: matched by name prefix: %s"
                  % describe(info))
            return info, candidates

    print("es-input-to-kodi: WARNING no device matches %r (GUID %r)"
          % (es_name, guid), file=sys.stderr)
    return None, candidates


# ------------------------------------------------------- kodi.log auswerten
# Kodi registriert jedes Geraet mit (JoystickManager.cpp):
#     isyslog("Initialized joystick %u: \"%s\", axes: %u, hats: %u, buttons: %u", ...)
# Genau das sind die Werte, gegen die CDevice::operator<() vergleicht.  Die
# Datei entsteht beim VORIGEN Lauf (batocera-kodi startet das Skript VOR
# kodi.bin, Kodi schneidet kodi.log erst beim Start auf) - sie liegt also
# immer noch bereit, wenn wir brauchen.
_KODI_RECORD = re.compile(
    r'Initialized joystick (\d+): "(.*?)", axes: (\d+), hats: (\d+), '
    r'buttons: (\d+)')


def read_kodi_record(log_path, expected_name):
    """Record aus dem kodi.log der vorigen Sitzung, sonst None."""
    try:
        with open(log_path, "r", errors="replace") as f:
            text = f.read()
    except (IOError, OSError):
        return None

    found = None
    for m in _KODI_RECORD.finditer(text):
        idx, name, axes, hats, buttons = m.groups()
        if name == expected_name:
            # Letzter Treffer gewinnt - kodi.log kann mehrere Sitzungen
            # enthalten, wenn Kodi neu gestartet wurde.
            found = {"index": int(idx), "name": name, "axes": int(axes),
                     "hats": int(hats), "buttons": int(buttons)}
    return found


def describe_record(provider, info, indexes):
    return ('name=%r provider=%s vid=%s pid=%s buttons=%d hats=%d '
            'axes=%d index=%s' % (
                info["name"], provider,
                "%04X" % info["vid"] if info.get("vid") else "-",
                "%04X" % info["pid"] if info.get("pid") else "-",
                info["buttons"], info["hats"], info["axes"],
                "/".join(str(i) for i in indexes)))


# ---------------------------------------------------------------- XML-Ausgabe
def write_keymaps(joy_actions, kb_actions, keymap_dir):
    if joy_actions:
        path = os.path.join(keymap_dir, "joystick.xml")
        with open(path, "w") as f:
            f.write('<?xml version="1.0" encoding="UTF-8"?>\n<keymap>\n'
                    '  <global>\n'
                    '    <joystick profile="game.controller.default">\n')
            for btn in sorted(joy_actions):
                f.write("      <%s>%s</%s>\n" % (btn, joy_actions[btn], btn))
            f.write("    </joystick>\n  </global>\n</keymap>\n")
        print("es-input-to-kodi: wrote %s (%d binds)" % (path, len(joy_actions)))

    if kb_actions:
        path = os.path.join(keymap_dir, "keyboard.xml")
        with open(path, "w") as f:
            f.write('<?xml version="1.0" encoding="UTF-8"?>\n<keymap>\n'
                    '  <global>\n    <keyboard>\n')
            for key in sorted(kb_actions):
                f.write("      <%s>%s</%s>\n" % (key, kb_actions[key], key))
            f.write("    </keyboard>\n  </global>\n</keymap>\n")
        print("es-input-to-kodi: wrote %s (%d binds)" % (path, len(kb_actions)))


CONTROLLER_ID = "game.controller.default"


def xml_attr(s):
    """Die vier XML-Meta-Zeichen.  Ohne das zerstoert ein Geraetename wie
    "Foo & Bar" die Datei: TinyXML scheitert am Parse, Refresh() liefert
    false, die Resource wird geloescht - und es gibt wieder keine Buttonmap."""
    return (str(s).replace("&", "&amp;").replace("<", "&lt;")
            .replace(">", "&gt;").replace('"', "&quot;").replace("'", "&apos;"))


# <appearance> fehlte bisher (leere <configuration />).  CStorageManager::
# GetAppearance() faellt dann auf "buttonMap.size() == 1" zurueck, was nur
# zufaellig funktioniert.  Explizit ist es richtig und macht GetAppearance
# beim ersten Datenbank-Treffer erfolgreich.
BUTTONMAP_TEMPLATE = """<?xml version="1.0" ?>
<buttonmap>
    <device name="{name}" provider="{provider}"{extra}>
        <configuration>
            <appearance id="{controller}" />
        </configuration>
        <controller id="{controller}">
{features}
        </controller>
    </device>
</buttonmap>
"""


def write_buttonmap(info, provider, btn_dir, indexes=(0, 1, 2, 3)):
    """Schreibt den <device>-Record, den CDevice::operator< verlangt.

    Der Dateiname ist fuer die Suche unerheblich - CJustABunchOfFiles
    indiziert ueber den XML-Inhalt (std::map<CDevice, ...>), nicht ueber den
    Namen.  Was ueberstimmen muss, sind die acht Felder, und `provider`
    gehoert dazu:

        provider "linux"  -> Zaehler aus /dev/input/js*, KEINE vid/pid
                             (CJoystickInterfaceLinux setzt keine)
        provider "udev"   -> Zaehler aus /dev/input/event*, mit vid/pid
                             (CJoystickUdev::GetProperties liest EVIOCGID)

    Uebergeben wird genau die Kombination, die der Aufrufer als Quelle
    gewaehlt hat - beide Varianten anzubieten waere inkorrekt, weil die
    Zaehler sich je nach Treiber unterscheiden (hier: 32/13 vs. 119/0).

    Weiterhin variabel, weil von aussen nicht sichtbar:
        index     m_nextJoystickIndex++ haengt von der Scan-Reihenfolge ab
        vid/pid   IsVidPidKnown() == (vid != 0 || pid != 0)
    """
    features = info.get("features") or {}
    feature_xml = "\n".join(
        '            <feature name="%s" %s />' % (xml_attr(k), v)
        for k, v in sorted(features.items()))
    if not feature_xml:
        feature_xml = "            <!-- no bindings from es_input.cfg -->"

    vid, pid = info.get("vid"), info.get("pid")
    # Nur wenn vid oder pid != 0 duerfen sie in der XML stehen - sonst
    # erzwingt SetVendorID() einen Wert, den das Laufzeit-Geraet nicht hat.
    vidpid_variants = []
    if vid or pid:
        vidpid_variants.append((vid, pid))
    vidpid_variants.append((None, None))

    written = []
    for index in indexes:
        for v_vid, v_pid in vidpid_variants:
            extra = ""
            if v_vid is not None:
                extra += ' vid="%04X" pid="%04X"' % (v_vid & 0xFFFF,
                                                     v_pid & 0xFFFF)
            extra += ' buttoncount="%d"' % info["buttons"]
            extra += ' hatcount="%d"' % info["hats"]
            extra += ' axiscount="%d"' % info["axes"]
            if index:
                extra += ' index="%d"' % index

            body = BUTTONMAP_TEMPLATE.format(
                name=xml_attr(info["name"]), provider=provider, extra=extra,
                controller=CONTROLLER_ID, features=feature_xml)

            fname = root_file_name(info["name"], v_vid, v_pid,
                                   info["buttons"], info["hats"],
                                   info["axes"], index=index)
            path = os.path.join(btn_dir, provider, fname + ".xml")
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w") as f:
                f.write(body)
            written.append(path)
    return written


# ---------------------------------------------------------------- main
def main():
    """Alle Fehler landen auf stderr - batocera-kodi leitet das nach
    /var/log/kodi.out.log um, damit ein Absturz des Skripts dort
    sichtbar ist und nicht stillschweigend verschluckt wird."""
    try:
        return _main()
    except Exception:                            # noqa: BLE001
        import traceback
        traceback.print_exc(file=sys.stderr)
        return 1


def _main():
    home = os.environ.get("HOME", "/root")
    kodi_home = os.path.join(home, ".kodi")

    es_input = os.environ.get("ES_INPUT_CFG")
    if not es_input or not os.path.exists(es_input):
        es_input = os.path.join(home, ".emulationstation", "es_input.cfg")
    if not os.path.exists(es_input):
        es_input = "/root/.emulationstation/es_input.cfg"
    if not os.path.exists(es_input):
        print("es-input-to-kodi: %s not found, skipping" % es_input,
              file=sys.stderr)
        return 0

    keymap_dir = os.path.join(kodi_home, "userdata", "keymaps")
    btn_base = os.path.join(kodi_home, "userdata", "addon_data",
                            "peripheral.joystick", "resources",
                            "buttonmaps", "xml")
    os.makedirs(keymap_dir, exist_ok=True)

    # Ueberreste der alten Versuche (falscher Name / falscher Pfad)
    for stale in glob.glob(os.path.join(keymap_dir, "gamecontroller.xml")):
        os.remove(stale)
    for stale in glob.glob(os.path.join(
            kodi_home, "userdata", "peripheral.joystick", "resources",
            "buttonmaps", "esmap-*.xml")):
        os.remove(stale)

    try:
        root = ET.parse(es_input).getroot()
    except ET.ParseError as e:
        print("es-input-to-kodi: cannot parse %s: %s - keeping the existing "
              "keymaps" % (es_input, e), file=sys.stderr)
        return 1

    joy_actions = {}
    kb_actions = {}
    joysticks = []          # [(deviceName, deviceGUID, {esname: (type, id, value)})]
    buttonmap_files = []
    problems = []           # frueher als die Tastatur-Schleife gebraucht

    for cfg in root.findall("inputConfig"):
        cfg_type = cfg.get("type")
        entries = {}
        for inp in cfg.findall("input"):
            entries[inp.get("name")] = (inp.get("type"),
                                        inp.get("id"),
                                        inp.get("value"))
        if cfg_type == "joystick":
            joysticks.append((cfg.get("deviceName") or "",
                              cfg.get("deviceGUID") or "",
                              entries))
        elif cfg_type == "keyboard":
            for esname, (_t, sid, _v) in entries.items():
                act = es_action(esname)
                if act is None:
                    problems.append(
                        "keyboard: ES action %r has no Kodi action - "
                        "skipped" % esname)
                    continue
                if sid is None:
                    problems.append(
                        "keyboard: %s has no key id - skipped" % esname)
                    continue
                try:
                    code = int(sid)
                except ValueError:
                    problems.append(
                        "keyboard: %s has non-numeric key id %r - skipped"
                        % (esname, sid))
                    continue
                key = sdl_to_kodi_key(code)
                if key is None:
                    problems.append(
                        "keyboard: %s (SDL key %d) has no Kodi key name - "
                        "skipped" % (esname, code))
                    continue
                if key in kb_actions:
                    if kb_actions[key] != act:
                        problems.append(
                            "keyboard: key %r is already bound to %r, %s "
                            "(%s) skipped" % (key, kb_actions[key], act,
                                              esname))
                    continue
                kb_actions[key] = act

    # --- joystick.xml: semantisch -> Aktion
    for _dev, _guid, entries in joysticks:
        for esname in entries:
            btn, act = es_button(esname), es_action(esname)
            if btn and act and btn not in joy_actions:
                joy_actions[btn] = act

    # --- Buttonmap -------------------------------------------------------
    # Zwei Quellen, weil die beiden Treiber anders zaehlen:
    #   "linux" -> /dev/input/js*   (auf diesem Bild aktiv, s. kodi.log)
    #   "udev"  -> /dev/input/event*
    # Kodi's own log - CLog::Init() is patched to /var/log/ in the kodi18
    # package, so the old <kodi_home>/temp/kodi.log never exists any more and
    # the record lookup silently always missed.
    kodi_log = "/var/log/kodi.log"

    for devname, guid, entries in joysticks:
        features = {}
        for esname, (etype, sid, value) in entries.items():
            kbtn = es_button(esname)
            if not kbtn or sid is None:
                continue
            try:
                isid = int(sid)
                ival = int(value or 0)
            except ValueError:
                # Ein defekter Eintrag darf nicht den ganzen Lauf (und damit
                # alle Keymaps) beenden.
                problems.append(
                    "joystick: %s has non-numeric id/value (%r/%r) - skipped"
                    % (esname, sid, value))
                continue
            if etype == "button":
                features[kbtn] = 'button="%d"' % isid
            elif etype == "hat":
                direction = hat_direction(ival)
                if direction:
                    features[kbtn] = 'hat="h%d%s"' % (isid, direction)
            elif etype == "axis":
                features[kbtn] = 'axis="%s%d"' % (
                    "-" if ival < 0 else "+", isid)

        # (a) Primärquelle: js-Knoten -> provider "linux", ohne vid/pid.
        js_nodes = find_js_devices(devname)
        # (b) Absicherung: event-Knoten -> provider "udev", mit vid/pid.
        info, all_devs = find_device(devname, guid)

        if not js_nodes:
            # Laut kodi.log ist "linux" die aktive Schnittstelle; ohne
            # js-Knoten fehlt genau der Record, den Kodi sucht.  Die
            # sichtbaren js-Knoten stehen weiter oben im Log.
            problems.append(
                "no /dev/input/js* matches %r - the \"linux\" record was "
                "not written (see the joystick node list above)" % devname)

        # CJoystickInterfaceLinux ruft nie SetHatCount auf, und joydev
        # kennt keine Hats (nur JS_EVENT_BUTTON/JS_EVENT_AXIS).  Eine
        # D-Pad-Belegung als "hat" kann dort also nie ankommen.
        if any('hat="' in v for v in features.values()):
            problems.append(
                "es_input.cfg maps directions as \"hat\", but Kodi's "
                "\"linux\" interface reports hatcount=0 (joydev has no "
                "hats) - the d-pad would not respond; configure the "
                "d-pad in EmulationStation as buttons instead")

        records = []
        for js in js_nodes:
            records.append(("linux", {
                "name": js["name"], "vid": None, "pid": None,
                "buttons": js["buttons"], "hats": 0, "axes": js["axes"],
                "node": js["node"], "features": features}))
        if info is not None:
            if "error" in info:
                problems.append("%s: %s" % (info["name"], info["error"]))
            else:
                records.append(("udev", dict(info, features=features)))

        if not records:
            problems.append(
                "no kernel input device matches %r (available: %s)" %
                (devname, ", ".join(d["name"] for d in all_devs) or "-"))
            continue

        # Record aus dem kodi.log der vorigen Sitzung: Kodi nennt dort
        # Index, axes, hats und buttons aus erster Hand - und zwar von der
        # Schnittstelle, die wirklich aktiv ist.  trifft das, reicht genau
        # dieser Index statt der Varianten 0..3.
        indexes = (0, 1, 2, 3)
        kodi_rec = read_kodi_record(kodi_log, records[0][1]["name"])
        if kodi_rec:
            indexes = (kodi_rec["index"],)
            print("es-input-to-kodi: record from kodi.log: index=%d axes=%d "
                  "hats=%d buttons=%d"
                  % (kodi_rec["index"], kodi_rec["axes"], kodi_rec["hats"],
                     kodi_rec["buttons"]))
        else:
            print("es-input-to-kodi: no kodi.log record yet, writing "
                  "index variants 0..3")

        for provider, rec in records:
            if kodi_rec:
                rec["buttons"] = kodi_rec["buttons"]
                rec["axes"] = kodi_rec["axes"]
                rec["hats"] = kodi_rec["hats"]
            print("es-input-to-kodi: expected device record: %s"
                  % describe_record(provider, rec, indexes))
            try:
                buttonmap_files.extend(
                    write_buttonmap(rec, provider, btn_base,
                                    indexes=indexes))
            except OSError as e:
                problems.append("write buttonmap: %s" % e)

    write_keymaps(joy_actions, kb_actions, keymap_dir)

    print("es-input-to-kodi: joystick=%d keyboard=%d buttonmaps=%d" %
          (len(joy_actions), len(kb_actions), len(buttonmap_files)))
    for p in buttonmap_files:
        print("es-input-to-kodi:   %s" % p)
    for p in problems:
        print("es-input-to-kodi: WARNING %s" % p, file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
