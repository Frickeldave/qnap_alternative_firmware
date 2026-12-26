# WSL2-Installation und Simulationstests

## Umfang

Diese Skripte richten eine x86_64-Buildumgebung unter WSL2 ein und pruefen den TS-410-MicroNAS-Generator ohne echte NAS-Hardware. Sie bauen kein Firmware-Image und greifen nicht auf Blockgeraete, Flash, GPIO oder Netzwerk-Schnittstellen des Hosts zu.

Getestet werden:

- Bash-Syntax des Builders und der Skripte.
- `init` und `check` in einem temporaeren Projektverzeichnis.
- Exakte Kernel- und Initramfs-Slotgroessen, Padding und SHA256-Dateien.
- Abbruch bei zu grossem Kernel oder Initramfs.
- qcontrol-Start mit simuliertem Luefterfehler, Daemon-Fehler und Erfolgsfall.
- Die Sperre des Root-Umschalts ohne erfolgreiche qcontrol-Pruefung.

Das temporaere Projekt einschließlich des erzeugten SSH-Schluessels wird nach den Tests geloescht.

## Voraussetzungen

- Windows mit WSL2 und Ubuntu oder Debian auf x86_64.
- Internet fuer apt und spaetere Buildroot-Downloads.
- Ein Benutzer mit sudo-Rechten fuer die Installation.

## 1. Voraussetzungen pruefen

Im Repository-Verzeichnis in WSL ausfuehren:

```sh
bash scripts/wsl-install.sh --check
```

Der Standardmodus ist ebenfalls `--check`. Es wird nichts installiert. Fehlen Programme, beendet das Skript mit einem Fehler und listet die fehlenden Befehle.

## 2. Pakete installieren

```sh
bash scripts/wsl-install.sh --install
```

Dieser ausdrueckliche Schritt aktualisiert die apt-Paketlisten und installiert die Buildroot-/Testabhaengigkeiten mit `sudo apt-get`. Es werden keine Dienste gestartet und keine Firmware- oder QEMU-Pakete installiert.

Anschliessend die Pruefung wiederholen:

```sh
bash scripts/wsl-install.sh --check
```

## 3. Tests ausfuehren

```sh
bash scripts/test-wsl.sh
```

Der Runner benoetigt Bash, Python 3 und `ssh-keygen`. Er installiert nichts und verwendet kein sudo. Die Python-Tests erzeugen ihre Projekt- und Image-Fixtures ausschliesslich unter `/tmp` beziehungsweise im temporaeren Systemverzeichnis.

Ein erfolgreicher Lauf bestaetigt nur die genannten Generator- und Mock-Tests. Er ist weder ein Cross-Build noch ein Boot- oder Hardwaretest.

## Warum kein TS-410-QEMU-Startskript enthalten ist

Die [QEMU-Dokumentation fuer ARM-Systeme](https://www.qemu.org/docs/master/system/target-arm.html) listet kein Kirkwood-/TS-410-Boardmodell. Ein TS-410-Kernel mit Device Tree auf `virt`, `versatilepb` oder einem anderen Board zu starten, wuerde andere Hardware voraussetzen und keine verlässliche Aussage ueber dieses Firmware-Projekt liefern.

Vor einem experimentellen QEMU-Ansatz muesste auf dem jeweiligen System mit `qemu-system-arm -machine help` geprueft werden, welche Boards tatsaechlich verfuegbar sind. Fuer eine reine Userland-Pruefung waere ausserdem ein separater, zum emulierten Board passender Kernel und Device Tree nötig. Das ist nicht Gegenstand dieser Skripte.

## Naechster echter Build

Nach erfolgreicher Installation koennen der eigentliche Cross-Build und die manuellen Hardwareschritte nach der [Build- und Hardwaretest-Anleitung](ts410-micronas-build-and-hardware-test.md) erfolgen. Vor jedem Flash-Zugriff bleiben vollstaendige Daten- und MTD-Backups sowie ein vorbereiteter TFTP-Rueckweg Pflicht.
