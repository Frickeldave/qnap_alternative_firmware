# Mitarbeit am TS-410-MicroNAS-Projekt

Danke für dein Interesse an diesem Projekt. Es ist ein **experimentelles Laborprojekt**, keine fertige oder sichere Firmware für den produktiven Einsatz.

Vor jeder Änderung bitte den [mehrstufigen Testplan](docs/testplan.md) und die [Evaluierungsmatrix](docs/evaluation-matrix.md) lesen. Die Stufen des Testplans dürfen nicht übersprungen werden.

## Aktuelle Sicherheitsregel

Beim Review wurde ein kritisches Problem beim Kernel-Imageformat gefunden: Der Builder erzeugt derzeit rohes `zImage + DTB` statt des für den dokumentierten U-Boot-Aufruf benötigten uImage. Bis der Fix und seine Tests gemergt sind, gilt **Stufe 1 als nicht bestanden**. Nicht auf einem NAS flashen.

Dokumentationsänderungen und genau die Arbeiten zur Behebung dieses Stufe-1-Problems sind jetzt ausdrücklich erlaubt. Alle anderen Teststufen bleiben gesperrt.

## Wie du helfen kannst

- Fehler mit klaren Schritten zur Reproduktion melden.
- Dokumentation in einfacher Sprache verbessern.
- Automatisierte Tests und Fehlerfall-Tests ergänzen.
- Build-, Rootfs-, Security- und Reproduzierbarkeitsprüfungen durchführen.
- Nach der jeweiligen Freigabe den verbindlich geforderten In-place-Upgrade-Pfad der alternativen Firmware einschließlich Daten-/Konfigurationserhalt und Rollback implementieren und testen.
- Review-Ergebnisse und verbleibende Grenzen in der Evaluierungsmatrix dokumentieren.
- Lizenz- und Herkunftsnachweise vervollständigen.

## Fehlerberichte

Ein guter Issue enthält:

1. Projekt-Commit oder Release-Version.
2. Host-System, zum Beispiel Ubuntu 24.04 in WSL2 auf x86_64.
3. Genauer Befehl und vollständige Fehlermeldung.
4. Erwartetes und tatsächliches Ergebnis.
5. Betroffene Stufe aus dem Testplan.
6. Protokolle und CI-Links, soweit sie keine geheimen Daten enthalten.

Bei Hardwarefragen zusätzlich Modell, CPU, RAM, Flash-Partitionen und verwendete Image-Hashes angeben. **Niemals private SSH-Schlüssel, Passwörter, Tokens oder vollständige Netzwerk-/Backupdateien anhängen.**

## Entwicklungsumgebung

Voraussetzung ist WSL2 oder natives Linux auf x86_64 mit Debian/Ubuntu:

```sh
git checkout main
git pull
bash scripts/wsl-install.sh --check
bash scripts/wsl-install.sh --install
bash scripts/test-wsl.sh
```

`--install` verwendet sudo und apt. Erkläre in deinem Beitrag, welche zusätzlichen Pakete oder externen Werkzeuge du warum benötigst.

## Branch und Pull Request

1. Von einem aktuellen `main` ausgehen.
2. Einen kurzen, themenbezogenen Branch erstellen, zum Beispiel `fix/uboot-image-format` oder `docs/testplan-ergaenzen`.
3. Nur zusammengehörige Änderungen committen.
4. Den Branch pushen und einen Pull Request mit **Summary** und **Verification** öffnen.
5. Auf Review und CI warten. Kritische Befunde werden vor einem Merge geklärt.

Commit-Botschaften kurz und im Imperativ halten, zum Beispiel:

```text
Fix uImage packaging for TS-41x
Add negative test for raw zImage
Document stage gates in test plan
```

Im Pull Request bitte angeben:

- Was wurde geändert und warum?
- Welche Befehle und Tests wurden ausgeführt?
- Welche echten Build-Artefakte wurden geprüft?
- Was wurde **nicht** getestet?
- Welche Testplan-Stufe wird dadurch betroffen?
- Welche Auswirkungen gibt es auf In-place-Upgrades, Daten, Konfiguration und Rollback?
- Gibt es Security-, Lizenz- oder Hardware-Auswirkungen?

## Verbindliche Prüfungen je Änderung

| Art der Änderung | Mindestens erforderlich |
|---|---|
| Nur Dokumentation | Lokale Links prüfen, CI abwarten, Aussagen auf Wahrheit und verständliche Sprache prüfen |
| Shell, Python oder Tests | `bash scripts/test-wsl.sh`, Syntaxprüfungen und CI |
| Builder, Kernel, Images oder Paketrezepte | Automatische Tests **und** echter Cross-Build **und** `evaluate-built.sh` ohne und mit `--qemu` |
| Bootformat oder Bootargs | Zusätzlich `mkimage -l`, positive und negative Format-Tests sowie dokumentierter Stock-Loader-Abgleich |
| Upgrade-, Update- oder Rollback-Mechanismus | Update auf vorhandener Installation, Erhalt von Daten und Konfiguration, Abbruchfälle und Rollback in Software-Tests; vor Release zusätzlich Hardware-Nachweis nach Stufe 8.5 |
| Rootfs oder Dienstkonfiguration | Rootfs-Evaluator, Rechte-/Schlüsselprüfung und konkrete Diensttests |
| Hardwareanleitung | Vollständiges Backup, TFTP-Rückweg und ausdrückliche Sicherheitsfreigabe nach Testplan-Stufe 7 |

Ein grüner CI-Lauf allein reicht bei Firmware-Änderungen nicht. Fixture- und Mock-Tests müssen von echten Artefakt- und Hardwaretests unterschieden werden.

## Sicherheitsregeln

- Niemals private Schlüssel, Passwörter, Tokens, Backups oder personenbezogene Netzwerkdaten committen.
- `ts410-lab/`, erzeugte Images und `keys/id_ed25519` nicht versionieren.
- Keine automatischen Flash-, Partitionierungs- oder Formatierbefehle hinzufügen.
- Testskripte standardmäßig ohne sudo und ohne Zugriff auf echte Blockgeräte auslegen.
- Netzwerk-Tests nur lokal oder mit ausdrücklicher Freigabe durchführen; keine öffentlichen Listener öffnen.
- Vor destruktiven Hardware-Tests immer Daten- und MTD-Backups sowie einen geprüften TFTP-Rückweg verlangen.
- Bei Unsicherheit lieber stoppen und den Befund dokumentieren, statt eine Stufe zu überspringen.

## Lizenzen und Fremdcode

Beim Einreichen von Code bestätigst du, dass du ihn beisteuern darfst und dass die Lizenz mit dem Projekt vereinbar ist.

Bei übernommenem Fremdcode bitte angeben:

- Quelle und Version.
- Urheber und Lizenz.
- Vorgenommene Änderungen.
- Erforderliche Lizenz- und Notice-Dateien.
- Gegebenenfalls ein Angebot für den entsprechenden Quelltext.

Keine Lizenztexte entfernen oder Herkunftsangaben verschleiern.

## Review-Kriterien

Ein Beitrag wird insbesondere auf diese Punkte geprüft:

- Korrektheit und Reproduzierbarkeit.
- Security und Umgang mit Schlüsseln.
- Verständliche Dokumentation und ehrliche Testgrenzen.
- Vollständige Tests für die geänderte Funktion.
- Aktualisierte Evaluierungsmatrix und Testplan-Stufen.
- Lizenz- und Herkunftsnachweise.
- Keine themenfremden Änderungen.

**Mergen ist keine Freigabe für den Produktivbetrieb.** Auch nach einem Merge gelten die Gates des Testplans und die verbleibenden Hardware-Voraussetzungen.
