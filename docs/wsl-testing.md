# WSL2-Installation und Evaluation

## Umfang

Die Skripte richten eine x86_64-Buildumgebung unter WSL2 ein und pruefen den TS-410-MicroNAS-Generator ohne echte NAS-Hardware. Die Test-Skripte bauen nicht automatisch ein Firmware-Image und greifen nicht auf Blockgeraete, Flash, GPIO oder Netzwerk-Schnittstellen des Hosts zu.

Die automatisierte Suite prueft:

- Bash- und Python-Syntax sowie `init` und `check` in einem temporaeren Projekt.
- Slotgroessen, Padding, SHA256-Dateien und Ueberlauf-Abbrueche.
- qcontrol mit Luefterfehler, Daemon-Fehler, fehlendem Socket und Erfolgsfall.
- Root-Umschalt-Sperre und den statischen Recovery-Pfad nach einem `switch_root`-Fehler.
- Samba-, Dropbear-, Syncthing- und DHCP-Konfiguration.
- Den Built-Artefakt-Evaluator anhand synthetischer Fixtures und simulierter Werkzeuge.

Das temporaere Projekt einschließlich des erzeugten SSH-Schluessels wird nach den Tests geloescht.

## Voraussetzungen

- Windows mit WSL2 und Ubuntu oder Debian auf x86_64.
- Internet fuer apt und spaetere Buildroot-Downloads.
- Ein Benutzer mit sudo-Rechten fuer die Installation.

## 1. Voraussetzungen pruefen

```sh
bash scripts/wsl-install.sh --check
```

Der Standardmodus ist ebenfalls `--check`. Es wird nichts installiert. Fehlen Programme, beendet das Skript mit einem Fehler und listet die fehlenden Befehle.

## 2. Pakete installieren

```sh
bash scripts/wsl-install.sh --install
```

Dieser Schritt aktualisiert die apt-Paketlisten und installiert Buildroot-, Test- und Evaluierungsabhaengigkeiten mit `sudo apt-get`. Dazu gehoeren `device-tree-compiler` und `qemu-user-static`. Es werden keine Dienste gestartet und kein `qemu-system-arm` fuer eine vorgetaeuschte TS-410-Systememulation installiert.

Anschliessend die Pruefung wiederholen:

```sh
bash scripts/wsl-install.sh --check
```

## 3. Automatisierte Tests ausfuehren

```sh
bash scripts/test-wsl.sh
```

Der Runner benoetigt Bash, Python 3 und `ssh-keygen`. Er installiert nichts und verwendet kein sudo. Die Python-Tests erzeugen ihre Projekt- und Image-Fixtures ausschliesslich in temporaeren Verzeichnissen.

Ein erfolgreicher Lauf bestaetigt Generator-, Konfigurations-, Mock- und Fixture-Tests. Er ist weder ein Cross-Build noch ein Boot- oder Hardwaretest.

## 4. Echtes Build-Labor evaluieren

Fuer ein neues Laborverzeichnis in WSL:

```sh
bash ./build-ts410-micronas.sh init ./ts410-lab
bash ./build-ts410-micronas.sh check ./ts410-lab
bash ./build-ts410-micronas.sh all ./ts410-lab
```

Der Build laedt Buildroot, Toolchain und Quellpakete und kann lange dauern. Danach zunaechst die statische Evaluation:

```sh
bash scripts/evaluate-built.sh ./ts410-lab
```

Der Evaluator prueft:

- SHA256-Dateien und exakte Slotgroessen.
- gzip-/cpio-Lesbarkeit und Pflichtdateien des Rescue-Initramfs.
- DTB-Modellname und 256-MiB-Speicherangabe mit `dtc`.
- Rootfs-Pflichtdateien, Pfade und Links, private Schluessel, Dateimodi und `nas`-UID/GID.
- Samba-Protokolle und Freigabe, Dropbear-Optionen sowie Syncthing-Bindung und Limits.

Optional folgen ARM-Userland-Smoke-Tests:

```sh
bash scripts/evaluate-built.sh ./ts410-lab --qemu
```

`--qemu` ist ausdrücklich optional. Es werden nur `--help`- beziehungsweise `--version`-Aufrufe von BusyBox, Dropbear, Samba und vorhandenem Syncthing mit `qemu-arm-static` ausgefuehrt. Es werden keine Dienste gestartet und keine Listener geoeffnet. Wenn Go installiert ist, wird zusaetzlich `GOARM=5` im Syncthing-Binary geprueft.

Die Fixture-Tests in CI pruefen den Evaluator selbst. Ein erfolgreicher Lauf gegen echte Build-Artefakte muss in WSL separat erfolgen; sein Ergebnis ist nicht allein aus dem CI-Lauf ableitbar.

## Warum kein TS-410-Systemboot mit QEMU enthalten ist

Die [QEMU-Dokumentation fuer ARM-Systeme](https://www.qemu.org/docs/master/system/target-arm.html) listet kein Kirkwood-/TS-410-Boardmodell. Ein TS-410-Kernel mit Device Tree auf `virt`, `versatilepb` oder einem anderen Board wuerde andere Hardware voraussetzen und keine verlaessliche Aussage ueber dieses Firmware-Projekt liefern.

`qemu-user-static` ist davon getrennt: Es prueft ARM-Binaries und deren Userland-Abhaengigkeiten, aber weder Kernel noch Kirkwood-Treiber oder Board-Boot.

## Offene Punkte und Hardwaretests

Die [Evaluierungsmatrix](evaluation-matrix.md) trennt bestandene Automatikpruefungen von offenen Build-, Userland- und Hardwarepunkten. Vor jedem Flash-Zugriff bleiben die [Build- und Hardwaretest-Anleitung](ts410-micronas-build-and-hardware-test.md), vollstaendige Daten- und MTD-Backups sowie ein vorbereiteter TFTP-Rueckweg Pflicht.
