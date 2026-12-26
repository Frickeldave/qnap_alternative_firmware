# TS-410 MicroNAS: Build und vorsichtiger Hardwaretest

## Status zuerst lesen

Das zugehörige Canvas **TS-410 MicroNAS Builder** erzeugt einen experimentellen Buildroot-Aussenbaum für **ausschliesslich das QNAP TS-410 mit Marvell 88F6281**. Es ist nicht für TS-410U, TS-419P+ oder andere 6282-Modelle geeignet.

**Wichtig:** Der Generator und seine textbasierten Prüfungen wurden getestet. Ein echter Cross-Build, das Anwenden der qcontrol-Patches, die entstehende Image-Grösse und der physische TS-410-Test sind noch nicht erfolgt. Es gibt deshalb noch kein freigegebenes Flash-Image. Nicht als produktives NAS und nicht direkt im Internet betreiben.

Ohne serielle Konsole ist eine Fehlersuche schwieriger. Ein funktionierender TFTP-Rückweg und vollständige Backups sind daher Pflicht, keine Option.

> **Diese Anleitung beschreibt nur die destruktive Erstinstallation, kein In-place-Upgrade.** Sie formatiert die Testplatte und überschreibt Flash-Bereiche. Die alternative Firmware muss später auf vorhandener Installation mit erhaltenen Daten und Konfigurationen sowie Rollback aktualisierbar sein; dieser Updater ist derzeit nicht implementiert. Diese Anleitung deshalb niemals als Update-Verfahren verwenden.

## Was der Builder vorsieht

- Buildroot 2025.02.20, Linux 6.12.117, BusyBox und glibc für ARMv5.
- LZMA-komprimierter Kernel und ein eigener DTS mit **256 MiB RAM** für das TS-410. Grundlage ist der Mainline-DTS `kirkwood-ts419-6281`, dessen inkludierte Datei sonst 512 MiB deklariert.
- Ein Rescue-Initramfs mit SSH, Netzwerk und qcontrol. Es flasht, partitioniert und formatiert nicht automatisch.
- qcontrol setzt vor einem Root-Wechsel nachweisbar volle Lüfterdrehzahl. Ohne funktionierende Lüftersteuerung bleibt das Rescue-System aktiv.
- Ein Festplatten-System mit Dropbear, SMB2/SMB3 nur über TCP/445 und optional Syncthing.
- SSH ausschliesslich mit Schlüsseln. Das Samba-Passwort wird erst auf dem NAS gesetzt.

Samba und Syncthing sind trotz des schlanken Kernels **nicht besonders speichersparsam**. Mit 256 MiB RAM können beide zusammen knapp werden. Syncthing ist ein experimenteller Eigenbau mit `GOARM=5`; die offiziellen ARM-Pakete verwenden laut [Syncthing-Build-Workflow](https://github.com/syncthing/syncthing/blob/v2.2.0/.github/workflows/build-syncthing.yaml) `GOARM=6` und passen daher nicht zum ARMv5-Ziel.

## 1. Auf dem PC bauen

Voraussetzungen sind ein **x86_64-Linux**, Internet, Bash, Python 3, curl, make, `lzma` (meist aus xz-utils), `ssh-keygen` und die übrigen Buildroot-Hostpakete. Für Syncthing zusätzlich Go 1.26.2 oder neuer.

Speichere den Code aus dem Canvas **TS-410 MicroNAS Builder** als `build-ts410-micronas.sh`. Der getestete Generatorstand ist Version 0.3.0 mit diesem SHA256:

```text
c1333d6e0296fbfefcdd147a3061c96753dcf11de8389c4547b61a829aa01197
```

Prüfen und bauen:

```sh
LAB="$(pwd)/ts410-lab"
sha256sum ./build-ts410-micronas.sh
bash ./build-ts410-micronas.sh init "$LAB"
bash ./build-ts410-micronas.sh check "$LAB"
bash ./build-ts410-micronas.sh all "$LAB"
```

Optional mit experimentellem Syncthing:

```sh
WITH_SYNCTHING=1 bash ./build-ts410-micronas.sh all "$LAB"
```

`check` prüft nur Syntax, Pflichtdateien, Slot-Konstanten und Schutzfunktionen. Es ersetzt weder Kompilieren noch Hardwaretests. Der Build prüft nach der Kconfig-Erzeugung zusätzlich, ob wichtige Optionen wie qcontrol und Samba tatsächlich aktiviert wurden.

Wichtige Ausgaben nach einem erfolgreichen Build:

- `ts410-lab/output/rescue/images/ts410-kernel-6281.bin`: Kernel plus genau ein DTB, auf exakt 2.097.152 Bytes aufgefüllt.
- `ts410-lab/output/rescue/images/ts410-rootfs1.bin`: Rescue-Initramfs, auf exakt 9.437.184 Bytes aufgefüllt.
- `ts410-lab/output/system/images/rootfs.tar.gz`: Systembasis für die manuelle Installation auf der Testplatte.
- `ts410-lab/output/system/images/rootfs.ext4`: alternatives 2-GiB-Image, für die folgende Anleitung nicht nötig.
- `ts410-lab/output/BUILD-INFO.txt`: Versionen, Prüfsummen und Teststatus.

**Bei einem Build-Fehler oder einer Überlauf-Meldung nichts flashen.** Insbesondere passt der Kernel nur dann in sein 2-MiB-Slot, wenn Kernel plus DTB höchstens 2.097.152 Bytes gross sind.

## 2. Daten und Original-Flash sichern

### 2.1 Modell und CPU auf dem laufenden QTS prüfen

Melde dich per SSH am originalen QTS an und führe aus:

```sh
getcfg System Model
grep "^Processor" /proc/cpuinfo
cat /proc/mtd
```

Nur weitermachen, wenn das Modell eindeutig **TS-410** und die CPU **88F6281** ist. Bei TS-410U, 88F6282 oder einem unklaren Ergebnis abbrechen. Die [QNAP-Hardwarespezifikationen](https://www.qnap.com/de-de/product/ts-410/specs/hardware) nennen 256 MiB DDR2, vier SATA-Bays und zwei LAN-Ports.

### 2.2 Zuerst alle Nutzdaten sichern

Erstelle eine vollständige Sicherungskopie aller Daten und prüfe stichprobenartig, ob du sie tatsächlich zurücklesen kannst. Die folgenden Schritte ersetzen QTS und formatieren die Testplatte.

### 2.3 MTD0 bis MTD5 sichern

Die folgende Anleitung folgt dem bei [Martin Michlmayrs Debian-Installationsbeschreibung](https://www.cyrius.com/debian/kirkwood/qnap/ts-41x/install/) dokumentierten Weg. Der Mountpoint des USB-Sticks kann abweichen:

```sh
mount | grep external
```

Beispiel mit `/share/external/sdi1`, unbedingt an den tatsächlich angezeigten Pfad anpassen:

```sh
mkdir -p /share/external/sdi1/ts410-backup
for n in 0 1 2 3 4 5; do
    cat "/dev/mtdblock$n" > "/share/external/sdi1/ts410-backup/mtd$n"
done
sync
umount /share/external/sdi1
```

Kopiere die sechs Dateien zusätzlich auf den PC. Erzeuge dort aus den **unveränderten Original-Backups** das QNAP-Recovery-Image:

```sh
cd ts410-backup
cat mtd0 mtd4 mtd5 mtd1 mtd2 mtd3 > F_TS-410_qnap
sha256sum mtd0 mtd1 mtd2 mtd3 mtd4 mtd5 F_TS-410_qnap > SHA256SUMS
```

Die ungewöhnliche Reihenfolge ist für das QNAP-Recovery-Image beabsichtigt. Bewahre `F_TS-410_qnap` und die einzelnen MTD-Dateien getrennt und schreibgeschützt auf.

### 2.4 TFTP-Rückweg vorbereiten

Lies vor dem Flashen die [QNAP-Recovery-Anleitung](https://www.cyrius.com/debian/kirkwood/qnap/ts-41x/recovery/) vollständig. Für das TS-410 muss der Dateiname mit `F_TS-410` beginnen. Der DHCP-Server muss `next-server` und `filename` passend setzen; auf dem TFTP-Server liegt dann `F_TS-410_qnap`.

Zum Auslösen wird typischerweise der Reset-Knopf etwa zehn Sekunden beim Einschalten gehalten. Erst nach zwei Signaltönen loslassen und die Recovery nicht unterbrechen. Das ursprüngliche Recovery-Image überschreibt dabei wieder Flash-Bereiche. Die MAC-Adresse im Recovery-Modus kann von der QTS-MAC abweichen.

## 3. Genau eine Testplatte auf dem PC vorbereiten

**Diese Schritte löschen die ausgewählte Platte vollständig.** Schliesse möglichst nur die Testplatte an, damit keine Datenplatte verwechselt wird. `/dev/sdX` ist nur ein Platzhalter.

```sh
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINTS
```

Identifiziere die Testplatte anhand Grösse, Modell und Transportweg. Ersetze `X` danach durch den korrekten Buchstaben und kontrolliere jeden Befehl erneut.

1. Mit `sudo fdisk /dev/sdX` ausschliesslich auf der Testplatte alle alten Partitionen löschen.
2. Eine primäre Partition 1 mit **+2G** für das System erstellen.
3. Eine primäre Partition 2 mit dem restlichen Platz für Daten erstellen und die Tabelle schreiben.
4. Dateisysteme und Labels erzeugen:

```sh
sudo mkfs.ext4 -L TS410ROOT /dev/sdX1
sudo mkfs.ext4 -L TS410DATA /dev/sdX2
```

Das System-Tar auf Partition 1 entpacken. `LAB` aus Abschnitt 1 zeigt auf das zuvor erzeugte Projektverzeichnis. Falls du eine neue Shell geöffnet hast, setze `LAB` erneut auf diesen absoluten Pfad:

```sh
sudo mkdir -p /mnt/ts410-root
sudo mount /dev/sdX1 /mnt/ts410-root
sudo tar --numeric-owner -xzf "$LAB/output/system/images/rootfs.tar.gz" -C /mnt/ts410-root
sudo umount /mnt/ts410-root
```

Danach die Testplatte **allein in Bay 1** des TS-410 einsetzen. Vorerst keine weiteren Platten einschieben.

## 4. Kernel und Rescue-Initramfs manuell schreiben

Dieser Schritt überschreibt die QTS-Kernel- und Rootfs-Partitionen. Er ist nur nach vollständigem Daten-Backup, MTD-Backup und vorbereitetem TFTP-Rückweg gedacht.

Kopiere die beiden Rescue-Dateien vom PC auf das QTS, beispielsweise:

```sh
scp "$LAB/output/rescue/images/ts410-kernel-6281.bin" admin@QNAP_IP:/tmp/
scp "$LAB/output/rescue/images/ts410-rootfs1.bin" admin@QNAP_IP:/tmp/
```

Auf dem QTS erneut Modell und CPU prüfen, dann Grössen und SHA256 mit den PC-Ausgaben vergleichen:

```sh
getcfg System Model
grep "^Processor" /proc/cpuinfo
wc -c /tmp/ts410-kernel-6281.bin /tmp/ts410-rootfs1.bin
sha256sum /tmp/ts410-kernel-6281.bin /tmp/ts410-rootfs1.bin
```

Erwartete Grössen sind exakt **2.097.152** und **9.437.184 Bytes**. Bei abweichender Grösse oder Prüfsumme abbrechen.

**Nicht das Debian-Skript `flash-debian` verwenden.** Das [Original-Skript](https://archive.debian.org/debian/dists/buster/main/installer-armel/current/images/kirkwood/network-console/qnap/ts-41x/flash-debian) verändert zusätzlich MAC-/U-Boot-Daten in mtd4 und gegebenenfalls `uLinux.conf` in mtd5. Diese Anleitung will ausschliesslich mtd1 und mtd2 schreiben und mtd0, mtd3, mtd4 sowie mtd5 unangetastet lassen.

Erst nach erneuter Kontrolle der beiden Gerätedateien:

```sh
cat /tmp/ts410-kernel-6281.bin > /dev/mtdblock1
cat /tmp/ts410-rootfs1.bin > /dev/mtdblock2
sync
reboot
```

Damit ist ein Rückweg zu QTS über das vorbereitete TFTP-Recovery nötig, falls der neue Kernel nicht startet oder kein SSH erreichbar ist.

## 5. Erster Start und Kontrolle ohne UART

Wegen LZMA und der alten CPU kann der Start einige Minuten dauern. Der Lüfter soll zunächst auf voller Drehzahl laufen.

- Prüfe in der DHCP-Clientliste deines Routers nach einem neuen Gerät.
- Falls kein DHCP-Lease zustande kommt, verwendet das Rescue-System auf `eth0` die Fallback-Adresse **192.168.1.100/24**.
- Die Portnummerierung kann von QTS abweichen. Bei Debian/Kirkwood ist `eth0` häufig der mit **LAN2** beschriftete Port. Im Zweifel beide Buchsen testen.
- Die MAC-Adresse kann anders als unter QTS aussehen, weil dieses Verfahren mtd4 nicht verändert.

SSH mit dem projekteigenen Schlüssel:

```sh
ssh -i "$LAB/keys/id_ed25519" root@192.168.1.100
```

Bei einer bekannten `known_hosts`-Warnung nach einem früheren anderen System den alten Eintrag für diese IP mit `ssh-keygen -R 192.168.1.100` entfernen und den neuen Hostschlüssel bewusst prüfen.

Das Rescue-System sucht nach einer Partition mit Label `TS410ROOT`. Funktioniert qcontrol und ist `/sbin/init` auf dieser Partition vorhanden, wechselt es automatisch auf das Festplatten-System. Sonst bleibt es als Rescue aktiv.

Wichtige Kontrollen auf dem NAS:

```sh
cat /run/qcontrol-status
free -m
mount
ip -4 addr show
dmesg | grep -Ei 'memory|sata|ata[0-9]|eth[01]|qnap|port multiplier'
```

Auf dem Festplatten-System zusätzlich:

```sh
/etc/init.d/S30qcontrol status
```

Kontrolliere insbesondere:

- Tatsächlich nutzbarer RAM etwa 256 MiB, nicht 512 MiB.
- qcontrol läuft und die Temperaturwerte sind plausibel.
- Lüfter, LEDs, Beeper, RTC und später auch Poweroff.
- Beide LAN-Ports und ihre MAC-Adressen.
- Die Testplatte und erst danach **einzeln nacheinander** alle vier Bays. Vier Bays hinter zwei SATA-Controllerports benötigen funktionierende Port-Multiplier-Erkennung; `CONFIG_SATA_PMP=y` allein beweist das nicht.
- Ein kontrollierter Reboot und ein erneuter Root-Wechsel.

Erst wenn diese Punkte stabil sind, weitere Platten verwenden. Keine produktiven Daten auf das experimentelle System lassen.

## 6. SMB freischalten

Prüfen, ob die Datenpartition gemountet ist:

```sh
mount | grep ' /srv/data '
```

Falls nicht, aber die Partition mit Label `TS410DATA` vorhanden ist:

```sh
mount LABEL=TS410DATA /srv/data
```

Danach ein separates Samba-Passwort für den Benutzer `nas` setzen:

```sh
smbpasswd -a nas
/etc/init.d/S91smb restart
```

Der Unix-Benutzer `nas` hat UID/GID 1000, `/bin/false` und ein gesperrtes Unix-Passwort. Das Samba-Passwort ist davon getrennt. Freigabe: `data` unter `/srv/data`, erreichbar beispielsweise als `smb://QNAP_IP/data` oder `\\QNAP_IP\data`.

SMB1 und NetBIOS/nmbd sind nicht vorgesehen. SMB2/SMB3 läuft nur auf TCP/445.

## 7. Optionales Syncthing nur über SSH-Tunnel

Nur relevant, wenn du mit `WITH_SYNCTHING=1` gebaut hast und `/usr/bin/syncthing` auf dem NAS existiert.

Auf dem PC:

```sh
ssh -i "$LAB/keys/id_ed25519" \
    -L 8384:127.0.0.1:8384 -N root@192.168.1.100
```

Während diese Sitzung läuft: `http://127.0.0.1:8384` im Browser öffnen. Die Weboberfläche bindet auf dem NAS nur an `127.0.0.1`. Richte dort eine eigene GUI-Authentifizierung ein und öffne weder 8384 noch Syncthing-Portfreigaben im Router.

Der Dienst ist auf `GOMEMLIMIT=128MiB`, `GOGC=50` und `GOMAXPROCS=1` begrenzt. Das ist ein Notbehelf für den Labortest, keine Garantie gegen Speicherknappheit neben Samba.

## 8. Zurück zu QTS

Bevorzugt das vorbereitete Original-Image `F_TS-410_qnap` über die dokumentierte QNAP-TFTP-Recovery zurückspielen. Nicht während des Schreibens ausschalten. Danach QTS starten und die Testplatte sowie die Daten aus den Backups kontrollieren.

Die Testpartitionen sind für QTS gegebenenfalls neu oder unbekannt. Formatierte Daten lassen sich nicht durch die Flash-Recovery zurückholen; dafür sind die getrennten Daten-Backups nötig.

## 9. In-place-Upgrade der alternativen Firmware

**Verbindliche Anforderung, derzeit nicht implementiert:** Ein späteres Update muss auf der vorhandenen MicroNAS-Installation laufen. Es darf weder ein komplettes Neuaufsetzen erfordern noch die Datenpartition formatieren. Nutzdaten und die ausdrücklich übernommenen Konfigurationen müssen erhalten bleiben; ein fehlgeschlagenes Update benötigt einen geprüften Rollback auf die vorherige funktionierende Version.

Dafür werden noch ein versionsgeprüfter Updater, ein atomares beziehungsweise anderweitig abgesichertes Update-Verfahren, ein Boot-/Rollback-Mechanismus und Migrationsregeln für die Konfiguration benötigt. Die Abschnitte 3 und 4 dieser Anleitung erfüllen diese Anforderungen ausdrücklich nicht und dürfen nicht dafür verwendet werden. Vor einer Release-Freigabe sind Update und Rollback nach dem [Testplan](testplan.md) in Abschnitt 8.5 nachzuweisen.

## Technische Quellen

- [QNAP TS-410 Hardwarespezifikationen](https://www.qnap.com/de-de/product/ts-410/specs/hardware)
- [Debian-Installation auf TS-41x/TS-42x](https://www.cyrius.com/debian/kirkwood/qnap/ts-41x/install/) und [Recovery](https://www.cyrius.com/debian/kirkwood/qnap/ts-41x/recovery/)
- [Mainline-Ausgangs-DTS `kirkwood-ts419-6281.dts`](https://github.com/torvalds/linux/blob/master/arch/arm/boot/dts/marvell/kirkwood-ts419-6281.dts), [inkludierte `kirkwood-ts219.dtsi`](https://github.com/torvalds/linux/blob/master/arch/arm/boot/dts/marvell/kirkwood-ts219.dtsi) und [`kirkwood-ts419.dtsi`](https://github.com/torvalds/linux/blob/master/arch/arm/boot/dts/marvell/kirkwood-ts419.dtsi)
- [qcontrol](https://www.hellion.org.uk/qcontrol/) sowie die [Revival-OS-v1.90-Paketquelle](https://github.com/LoreXaI/Revival-OS/tree/v1.90/buildroot/package/revival-qcontrol) für die vier eingebetteten Patches
- [Buildroot](https://buildroot.org/) und [Buildroot-2025.02.20-Kernelhashes](https://github.com/buildroot/buildroot/blob/2025.02.20/linux/linux.hash)