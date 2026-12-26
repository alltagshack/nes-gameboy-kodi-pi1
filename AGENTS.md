# Hinweise für die Arbeit an diesem Projekt (auch für Agenten)

## Builds: selektiv, nie pauschal aufräumen

Ein vollständiger Neubau kostet auf diesem Host schnell eine Stunde oder mehr
(Kodi 18 allein ~43 min, Kernel mit Konfigurationsänderung ~30 min). Deshalb
gilt:

- **Kein `./build.sh clean`, kein `make -C buildroot clean` und kein
  `rm -rf buildroot/output/build/<paket>-*`**, solange das Paket nicht aus dem
  Baum entfernt wurde oder das Quellverzeichnis nachweislich kaputt ist.
- Stattdessen die selektiven Buildroot-Ziele benutzen (in `build.sh`
  verfügbar):
  - Quelltext/Patch eines bestehenden Pakets geändert:
    `./build.sh rebuild <paket>` (Build + Install, Konfiguration und
    Objektdateien bleiben erhalten)
  - `.mk`/Configure-Flags geändert (z. B. `--enable-...`/`--disable-...`):
    `./build.sh reconfigure <paket>` (Configure, Build + Install; CMake-/
    Autotools-Objekte werden inkrementell wiederverwendet)
  - Neues Paket deaktiviert/entfernt: nur dessen Build-Verzeichnis löschen und
    die installierten Dateien aus `buildroot/output/target` und
    `buildroot/output/host/arm-buildroot-linux-gnueabihf/sysroot` (Staging)
    anhand der `buildroot/output/build/<paket>-*/.files-list*.txt` entfernen.
    Andere Pakete nicht anfassen.
  - Defconfig-Änderung: `./build.sh` wendet sie an. Pakete, deren
    Configure-Flags sich dadurch ändern, gezielt mit `reconfigure` neu bauen.
  - Kernel-Fragment (`board/pi1/linux.fragment`): Jede Konfigurationsänderung
    lässt Kbuild wegen `auto.conf` breit neu übersetzen. Nur ändern, wenn
    wirklich nötig, mehrere Kernel-Änderungen bündeln und die Bauzeit vorher
    ansagen.
- Falls man wirklich manuell Stamps zurücksetzen muss: nur die betroffenen
  `.stamp_*`-Dateien (`.stamp_configured`, `.stamp_built`, ...) löschen, nicht
  das ganze Build-Verzeichnis. Vorher/nachher die Objektzahl prüfen.
- Vor einem längeren Rebuild dem Nutzer sagen, *was* neu gebaut wird (volles
  Paket vs. inkrementell) und grob wie lange es dauert.

## build.sh

- **`build.sh` niemals bearbeiten, während ein Build läuft**: Bash liest das
  Skript während der Ausführung über Offsets; Änderungen führen zu falschen
  Syntaxfehlern.
- Paketquellen liegen im Repo unter `package/` und werden von `build.sh` nach
  `buildroot/package/` synchronisiert. Buildroot merkt Änderungen an `.mk`
  oder Config.in nicht von selbst, deshalb nach solchen Änderungen
  `./build.sh reconfigure <paket>` verwenden.

## Projektkontext

- Standard-Display-Stack ist der Legacy-Stack (DispmanX, `fbcp-ili9341`,
  Kodi 18/MMAL über `vc-userland`). KMS/Mesa/libdrm/GBM/`kms2fb` sind entfernt.
- Die Build-Ausgabe liegt in `buildroot/output/` (git-ignoriert); Logs auf dem
  Gerät unter `/roms/`.
