# Mehrstufiger Testplan für das TS-410-MicroNAS

## Die wichtigste Regel zuerst

**Die Stufen müssen in der Reihenfolge 1, 2, 3 und so weiter bearbeitet werden. Eine Stufe darf erst begonnen werden, wenn die vorherige Stufe nachweisbar bestanden ist.**

Ein „Gate“ ist dabei wie ein Tor: Ist es rot, wird gestoppt. Ist es grün, darf die nächste Stufe beginnen. Ein bloßes „würde wahrscheinlich funktionieren“ reicht nicht.

> **Aktueller Status: Stufe 1 ist nicht bestanden.** Beim Review wurde festgestellt, dass der Builder derzeit ein rohes `zImage + DTB` statt des für den dokumentierten U-Boot-Aufruf benötigten uImage erzeugt. Bis der Fix und seine Format-Tests gemergt sind, darf nicht mit Stufe 2 fortgefahren werden. Auf kein NAS flashen.

## Verbindliche Anforderung: In-place-Upgrade

Die **alternative Firmware** muss auf einer bereits eingerichteten Installation aktualisiert werden können. Ein Update darf kein komplettes Neuaufsetzen erfordern und die Datenpartition nicht formatieren. Nutzdaten und die übernommenen Konfigurationen müssen erhalten bleiben. Ein fehlgeschlagenes Update muss über einen geprüften Rollback auf die vorherige funktionierende Version zurückführen können.

**Diese Anforderung ist derzeit nicht implementiert.** Die vorhandene Hardwareanleitung beschreibt eine destruktive Erstinstallation mit Formatieren der Testplatte und Überschreiben von Flash-Bereichen. Sie ist ausdrücklich **kein Upgrade-Verfahren**. Bis Update, Daten-/Konfigurationserhalt und Rollback nachgewiesen sind, gibt es keine Release-Freigabe.

## Übersicht der Gates

| Stufe | Thema | Wann ist die Stufe bestanden? |
|---|---|---|
| 1 | Kritische Korrekturen | uImage-Fix und Format-Tests sind gemergt; keine kritischen Review-Punkte mehr offen |
| 2 | WSL2 und automatische Tests | Installation und sämtliche automatisierten Tests laufen fehlerfrei |
| 3 | Echter Cross-Build | Rescue- und System-Build enden erfolgreich; alle Pflichtdateien und Hashes sind vorhanden |
| 4 | Statische Artefakt-Prüfung | Evaluator und manuelle Boot-/Image-Checkliste sind fehlerfrei |
| 5 | ARM-Userland und optional Syncthing | qemu-user-Tests bestehen; Syncthing entweder ebenfalls bestanden oder ausdrücklich als ungetestet markiert |
| 6 | Fehlerfälle, Security und Reproduzierbarkeit | Alle Fehlerfall-Tests und Security-Checks bestehen; der zweite Build erzeugt identische Hashes |
| 7 | Review vor dem Hardwaretest | Matrix, Protokoll und Software-Tests sind vollständig; In-place-Upgrade ist implementiert; eine zweite Person erteilt schriftliches Go |
| 8 | Optionaler Hardwaretest | Jeder Hardware-Abschnitt einschließlich In-place-Upgrade und Rollback ist einzeln bestanden; bei jedem Unsicherheitspunkt wird gestoppt |

## Kleine Begriffserklärung

- **WSL2:** Linux innerhalb von Windows. Hier werden die Builds vorbereitet und geprüft.
- **Build:** Das Übersetzen der Quelltexte in ein lauffähiges System.
- **Image:** Eine Datei, die Kernel oder Dateisystem enthält.
- **uImage:** Ein Kernel-Image mit zusätzlicher U-Boot-Kopfzeile. Beim aktuellen Projekt muss diese Kopfzeile noch ergänzt werden.
- **Rootfs:** Das Dateisystem mit Programmen und Konfigurationen.
- **In-place-Upgrade:** Aktualisierung der vorhandenen Installation ohne komplettes Neuaufsetzen; Daten und Konfiguration bleiben erhalten.
- **Rollback:** Rücksprung auf die vorherige funktionierende Version, wenn ein Update fehlschlägt.
- **CI:** Automatische Tests, die GitHub nach einem Push oder Pull Request ausführt.
- **Exit-Code 0:** Der Befehl wurde erfolgreich beendet. Ein anderer Wert bedeutet meist einen Fehler.
- **qemu-user:** Startet einzelne ARM-Programme auf einem x86-Computer, ohne den ganzen NAS zu starten.
- **Hash/SHA256:** Ein Fingerabdruck einer Datei. Schon eine kleine Änderung erzeugt einen anderen Fingerabdruck.
- **Mock:** Ein nachgebauter Ersatz für echte Hardware. Ein Mock beweist nicht, dass die echte Hardware funktioniert.
- **Evaluator:** Ein Skript, das fertige Build-Dateien automatisch untersucht.

## Stufe 1 – Kritische Korrekturen abschließen

### Ziel

Die bekannten kritischen Fehler aus dem Review sind behoben. Erst danach darf überhaupt mit der Testumgebung fortgefahren werden.

### Erledigen

- [ ] Der Builder erzeugt ein gültiges **uImage** und nicht mehr nur rohes `zImage + DTB`.
- [ ] Load-Adresse und Entry-Point passen zum dokumentierten TS-41x-Bootverfahren.
- [ ] `mkimage -l` kann das erzeugte Image lesen.
- [ ] Der Evaluator prüft uImage-Magic, Image-Inhalt und Padding.
- [ ] Es gibt einen positiven Test mit gültigem uImage und einen negativen Test mit rohem zImage.
- [ ] Die Security-Prüfung zu Buildroot, Kernel, externer Toolchain und Go ist dokumentiert.
- [ ] Es gibt keine offenen kritischen Review-Punkte mehr.

### Gate

**Grün erst, wenn der Fix gemergt ist, CI und die neuen Format-Tests bestanden haben und eine zweite Person das Imageformat geprüft hat.**

Wenn einer der Punkte fehlt: **Stopp. Nicht mit Stufe 2 fortfahren.**

## Stufe 2 – WSL2 einrichten und automatische Tests ausführen

### Voraussetzung

Stufe 1 ist grün und der Fix befindet sich im ausgecheckten `main`-Stand.

### Befehle

In WSL2 im Repository-Verzeichnis ausführen:

```sh
git checkout main
git pull
uname -m
bash scripts/wsl-install.sh --check
bash scripts/wsl-install.sh --install
bash scripts/wsl-install.sh --check
bash scripts/test-wsl.sh
```

`uname -m` muss `x86_64` ausgeben. `--install` darf sudo und apt verwenden. Die beiden `--check`-Aufrufe installieren nichts.

### Gate

- Architektur ist `x86_64`.
- Der letzte Check meldet keine fehlenden Programme.
- Alle automatisierten Tests bestehen. Aktuell sind es 18; durch den Stufe-1-Fix können es mehr werden.
- Es gibt keine roten CI-Läufe.

Bei fehlenden Paketen oder roten Tests: **Stopp und Fehlerprotokoll erstellen.**

## Stufe 3 – Ersten echten Cross-Build durchführen

### Was hier passiert

Jetzt werden echte Programme übersetzt. Das kann lange dauern und lädt viele Dateien aus dem Internet. Es wird weiterhin nichts auf ein NAS geschrieben.

### Befehle

```sh
bash ./build-ts410-micronas.sh init ./ts410-lab
bash ./build-ts410-micronas.sh check ./ts410-lab
bash ./build-ts410-micronas.sh all ./ts410-lab
```

`init` darf nur in ein neues oder leeres Verzeichnis ausgeführt werden. Dabei wird ein privater SSH-Schlüssel erzeugt. Diese Datei nicht hochladen oder per E-Mail verschicken.

### Größen und Hashes prüfen

```sh
wc -c ./ts410-lab/output/rescue/images/ts410-kernel-6281.bin
wc -c ./ts410-lab/output/rescue/images/ts410-rootfs1.bin
(cd ./ts410-lab/output/rescue/images && sha256sum -c SHA256SUMS)
(cd ./ts410-lab/output/system/images && sha256sum -c SHA256SUMS)
```

Erwartete Größen:

- Kernel: **2.097.152 Bytes**
- Rescue-Initramfs: **9.437.184 Bytes**

### Gate

- Alle drei Build-Befehle enden mit Exit-Code 0.
- `output/BUILD-INFO.txt` ist vorhanden.
- Beide Größen stimmen exakt.
- Alle SHA256-Prüfungen melden `OK`.
- qcontrol-Patches wurden angewendet und kompiliert.

Bei einem Fehler: **Nicht flashen und nicht mit Stufe 4 fortfahren.**

## Stufe 4 – Build-Artefakte statisch prüfen

### Automatische Prüfung

```sh
bash scripts/evaluate-built.sh ./ts410-lab
```

### Zusätzlicher manueller Check

```sh
mkimage -l ./ts410-lab/output/rescue/images/ts410-kernel-6281.bin
```

Danach diese Punkte persönlich abhaken:

- [ ] `mkimage -l` zeigt ein gültiges uImage mit passenden Adressen.
- [ ] Der Evaluator bestätigt Inhalt und Padding, nicht nur Dateigrößen.
- [ ] Die DTB enthält 256 MiB und die beabsichtigten `model`- und `compatible`-Werte.
- [ ] Die verwendeten `bootargs` und die Initrd-Adresse sind dokumentiert und zum Stock-Loader passend.
- [ ] Keine privaten Schlüssel, Hostkeys oder für alle beschreibbaren Programmdateien (`world-writable`) sind im Rootfs.
- [ ] Samba, Dropbear und Syncthing entsprechen der Sicherheitscheckliste.

### Gate

Evaluator und `mkimage -l` enden erfolgreich **und** jeder manuelle Punkt ist mit „ja“ beantwortet. Sonst Stopp.

## Stufe 5 – ARM-Programme und optional Syncthing testen

### ARM-Userland

```sh
bash scripts/evaluate-built.sh ./ts410-lab --qemu
```

Es werden nur Hilfe- und Versionsaufrufe gestartet. Es sollen keine Dienste oder Netzwerk-Listener gestartet werden.

### Optionaler Syncthing-Block

Nur wenn Syncthing wirklich benötigt wird:

```sh
WITH_SYNCTHING=1 bash ./build-ts410-micronas.sh all ./ts410-lab
bash scripts/evaluate-built.sh ./ts410-lab --qemu
go version -m ./ts410-lab/packages/syncthing | grep GOARM=5
```

Zusätzlich muss vor dem ersten echten Start die GUI-Authentifizierung festgelegt sein.

### Gate

- BusyBox, Dropbear und Samba bestehen die qemu-user-Aufrufe.
- Falls Syncthing aktiviert wurde: Build, qemu-user und `GOARM=5` bestehen ebenfalls.
- Falls Syncthing nicht aktiviert wurde: Im Protokoll steht deutlich **„Syncthing nicht getestet“**. Dann darf später auch nicht behauptet werden, Syncthing funktioniere.

## Stufe 6 – Fehlerfälle, Security und Reproduzierbarkeit

### 6.1 Fehlerfälle

Die erweiterte Testsuite muss mindestens diese Fälle abdecken:

- Lüfter lässt sich nicht auf volle Drehzahl setzen.
- qcontrol-Daemon startet nicht.
- qcontrol-Socket fehlt.
- Rootfs-Label fehlt.
- Mount schlägt fehl.
- `/sbin/init` fehlt.
- `switch_root` wird abgebrochen; qcontrol und SSH müssen wieder starten.
- DHCP schlägt fehl; der dokumentierte Fallback muss greifen.

Fehlt ein Fall, ist Stufe 6 nicht bestanden. Ein Mock-Ergebnis wird nicht als Hardwareresultat ausgegeben.

### 6.2 Zweiten unabhängigen Build vergleichen

Verwende exakt dieselben Optionen wie für das zuletzt geprüfte Labor aus Stufe 5. Wenn du dort Syncthing aktiviert hast, muss `WITH_SYNCTHING=1` auch bei diesem `all`-Befehl davorstehen. Sonst entstehen Unterschiede nur durch verschiedene Einstellungen.

**Wichtig:** `init` erzeugt in einem neuen Labor sonst einen neuen SSH-Schlüssel. Dadurch wären die Images zwangsläufig verschieden. Kopiere deshalb nach `init` den vorhandenen Schlüssel aus dem ersten Labor nur lokal in das zweite Labor. Diese Schlüssel niemals committen, hochladen oder per E-Mail verschicken.

```sh
bash ./build-ts410-micronas.sh init ./ts410-lab-repro
cp ./ts410-lab/keys/id_ed25519 ./ts410-lab-repro/keys/id_ed25519
cp ./ts410-lab/keys/id_ed25519.pub ./ts410-lab-repro/keys/id_ed25519.pub
cp ./ts410-lab/keys/id_ed25519.pub ./ts410-lab-repro/keys/authorized_keys
chmod 600 ./ts410-lab-repro/keys/id_ed25519
chmod 644 ./ts410-lab-repro/keys/id_ed25519.pub ./ts410-lab-repro/keys/authorized_keys
bash ./build-ts410-micronas.sh check ./ts410-lab-repro
bash ./build-ts410-micronas.sh all ./ts410-lab-repro
diff -u ./ts410-lab/output/rescue/images/SHA256SUMS ./ts410-lab-repro/output/rescue/images/SHA256SUMS
diff -u ./ts410-lab/output/system/images/SHA256SUMS ./ts410-lab-repro/output/system/images/SHA256SUMS
```

Beide `diff`-Befehle müssen ohne Ausgabe enden und Exit-Code 0 liefern. `BUILD-INFO.txt` wird wegen des Zeitstempels nicht verglichen.

### 6.3 Security- und Lizenzcheck

- [ ] Keine privaten Schlüssel oder Zugangsdaten im Repository oder Image.
- [ ] Dateirechte und Benutzer `nas` sind korrekt.
- [ ] SMB2/SMB3, SSH-Schlüssel und localhost-GUI sind geprüft.
- [ ] GUI-Authentifizierung und offene Ports sind dokumentiert.
- [ ] Abhängigkeiten wurden auf aktuelle Security-Fixes geprüft.
- [ ] Lizenz- und Third-Party-Dateien sind vollständig.
- [ ] Keine kritischen oder hohen offenen Befunde.

### Gate

Alle Fehlerfall-Tests bestehen, beide Hash-Vergleiche sind vollständig leer und jeder Security-Punkt ist dokumentiert. Schon ein Hash-Unterschied bedeutet: Reproduzierbarkeit nicht bestanden. Ursache beheben und Stufe 6 wiederholen. Sonst Stopp.

## Stufe 7 – Review und Go für den Hardwaretest

### Erledigen

- [ ] `docs/evaluation-matrix.md` enthält die echten Ergebnisse aller vorherigen Stufen.
- [ ] Das Testprotokoll aus dem Anhang ist vollständig.
- [ ] Commit-Hash und Image-Hashes sind festgehalten.
- [ ] Bekannte Einschränkungen stehen in den Release-Notizen.
- [ ] Der In-place-Upgrade-Pfad ist implementiert; Update, Daten-/Konfigurationserhalt und Rollback sind in Software-Tests nachgewiesen.
- [ ] Eine zweite Person hat Code, Images, Upgrade-Pfad und Protokoll unabhängig geprüft.
- [ ] Diese zweite Person erteilt das Go für den kontrollierten Hardwaretest **schriftlich**.

### Gate

Ohne vollständige Matrix, vollständiges Protokoll, nachgewiesenen In-place-Upgrade-Pfad und schriftliches Go einer zweiten Person gibt es **keinen Hardwaretest**. Ein produktives Release ist zusätzlich erst nach dem bestandenen Hardwaretest einschließlich Upgrade und Rollback in Stufe 8 erlaubt.

## Stufe 8 – Optionaler Test auf echter Hardware

**Diese Stufe ist derzeit ohne NAS nicht ausführbar.** Eine reine Software-Evaluation kann ohne sie abgeschlossen werden; eine Release-Freigabe ist ohne die Abschnitte 8.1 bis 8.6 dagegen nicht möglich.

Niemals mit produktiven Daten arbeiten. Die ausführlichen Schritte stehen in der [Build- und Hardwaretest-Anleitung](ts410-micronas-build-and-hardware-test.md). Diese Anleitung ersetzt keine fachkundige Begleitung.

### 8.1 Identität und Backups

- Modell ist eindeutig TS-410, CPU ist 88F6281.
- Alle Nutzdaten sind gesichert und stichprobenartig zurückgelesen.
- MTD0 bis MTD5 sind gesichert und die Hashes sind geprüft.

**Bei unklarem Modell oder fehlendem Backup: Stopp.**

### 8.2 Recovery vor dem Flashen

- TFTP-Rückweg ist vorbereitet.
- Die Recovery-Datei trägt das Präfix `F_TS-410`.
- Der Rückweg wurde verstanden und die erforderlichen Zugangsdaten liegen bereit.

**Ohne funktionierenden Rückweg: Stopp.**

### 8.3 Testplatte und Flashen

- Ausschließlich eine entbehrliche Testplatte ist angeschlossen.
- Alle anderen Platten sind entfernt.
- Gerätedateien und Image-Hashes wurden unmittelbar vorher erneut kontrolliert.

Die manuellen Schritte aus der Hardwareanleitung werden nur von einer Person ausgeführt, die deren Bedeutung verstanden hat.

### 8.4 Boot und Dienste

- Lüfter läuft nachweisbar auf voller Drehzahl.
- Rescue-SSH funktioniert mit dem eigenen Schlüssel.
- Root-Wechsel, Netzwerk, Samba und optional Syncthing werden einzeln geprüft.
- Beide LAN-Ports und die SATA-Bays werden erst nacheinander und später alle gemeinsam getestet.

**Bei fehlender Lüftersteuerung, unbekannten Platten oder instabilem Boot: Stopp und Recovery vorbereiten.**

### 8.5 In-place-Upgrade und Rollback

**Voraussetzung:** Ein in Stufe 7 freigegebener Updater und zwei geprüfte Firmware-Versionen sind vorhanden. Derzeit fehlt dieser Updater; dieser Abschnitt ist deshalb noch nicht ausführbar.

- Die Ausgangsversion, Image-Hashes und ein Daten-/Konfigurationsbestand sind dokumentiert.
- Das Update läuft auf derselben Installation, ohne komplettes Neuaufsetzen und ohne Formatieren der Datenpartition.
- Nutzdaten, Samba-Freigaben, SSH-Zugang und die ausdrücklich zu übernehmenden Konfigurationen funktionieren nach dem Update weiterhin.
- Der Rollback auf die vorherige Version ist in einer geeigneten Testumgebung und danach im freigegebenen Hardwaretest mit entbehrlicher Testplatte nachgewiesen.
- Abbruch- und Stromausfallszenarien sind nur nach separat freigegebener Testmethode geprüft; dabei dürfen keine produktiven Daten verwendet werden.

**Solange ein Updater oder ein Rollback-Nachweis fehlt: Stopp. Die Erstinstallationsanleitung nicht als Update verwenden.**

### 8.6 Rückweg

- QTS-Recovery wurde durchgeführt.
- QTS startet.
- Testplatte und zurückgesicherte Daten wurden kontrolliert.

Erst nach diesem abgeschlossenen Rückweg darf der Hardwaretest als beendet gelten.

### Gate

Der Hardwaretest ist erst bestanden, wenn die Abschnitte 8.1 bis 8.6 vollständig und ohne offenen Stopp-Punkt durchlaufen wurden. Andernfalls gilt er als nicht bestanden und das Ergebnis darf nicht als Hardware- oder Release-Freigabe verwendet werden.

## Anhang: Testprotokoll zum Kopieren

```text
Projekt-Commit:
Name der testenden Person:
Datum und Zeitzone:
Host-System und WSL-Version:

Stufe:
Voraussetzung der vorherigen Stufe bestätigt: ja/nein
Verwendete Befehle:
Erwartetes Ergebnis:
Tatsächliches Ergebnis:
Exit-Codes:
Image-Hashes:
Protokolldatei oder CI-Link:
Abweichungen und deren Erklärung:
Offene Risiken:
Gate: bestanden/nicht bestanden
Freigabe für nächste Stufe durch:
```

Bei „nein“ oder einer unklaren Antwort ist die Stufe nicht bestanden.
