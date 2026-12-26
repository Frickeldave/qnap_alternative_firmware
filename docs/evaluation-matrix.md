# Evaluierungsmatrix

Die Matrix trennt automatisiert nachgewiesene Eigenschaften von Pruefungen, die erst mit echten Build-Artefakten oder Hardware aussagekraeftig werden. **Verbindlich ist der [mehrstufige Testplan](testplan.md); Stufen duerfen nicht uebersprungen werden.**

> **Aktuell ist Stufe 1 wegen des offenen uImage-Problems nicht bestanden.**

| Anforderung | Pruefung ohne NAS | Aktueller Nachweis | Verbleibende Grenze |
|---|---|---|---|
| Kernel-Imageformat | `mkimage -l` sowie positive und negative Format-Tests | **Kritisch offen:** Builder erzeugt rohes `zImage + DTB` | In Stufe 1 beheben; vorher keine weiteren Stufen und kein Flashen |
| In-place-Upgrade der alternativen Firmware | Update-, Daten-/Konfigurationserhalt- und Rollback-Tests auf vorhandener Installation | **Nicht implementiert:** vorhandene Anleitung ist eine destruktive Erstinstallation | Vor Release Pflicht: keine Datenpartition formatieren, Update und Rollback softwareseitig und auf Hardware nachweisen |
| Security-Stand | Buildroot-, Kernel-, Toolchain- und Go-Review | 2025.02.21 und Linux 6.12.119 sind verfuegbar; Projekt pinnt 2025.02.20/6.12.117 | Vor Release aktualisieren oder Abweichung begruenden |
| Builder-Syntax und Projektgeruest | `scripts/test-wsl.sh`, GitHub Actions | Automatisiert bestanden | Kein Cross-Build |
| Kernel-/Initramfs-Slots und SHA256 | Packaging-Tests und `evaluate-built.sh` | Fixture-Tests bestanden; Evaluator vorbereitet | Echte Build-Artefakte noch auswerten |
| Ueberlauf-Abbruch | Zu grosse Kernel-/Initramfs-Fixtures | Automatisiert bestanden | Reale Kernelgroesse erst nach Build bekannt |
| qcontrol-Startsperre | Luefter-, Daemon- und Socket-Mocks | Automatisiert bestanden | Patch-Anwendung, Kompilierung und echte GPIO-Funktion offen |
| Root-Umschalt und Recovery | Statische Guard-/Recovery-Pfad-Tests | Automatisiert bestanden | Dynamischer Boot und Fehlerinjektion im echten Initramfs offen |
| Samba-Konfiguration | Generator-Tests und Rootfs-Evaluator | Generierte Konfiguration automatisiert geprueft | Echtes Rootfs, `testparm` und SMB-Clients offen |
| Dropbear-Schluesselmodell | Options- und Rootfs-Pruefung | Generierte Konfiguration automatisiert geprueft | Echtes Binary und SSH-Login offen |
| Syncthing-Bindung und Limits | Generator- und Rootfs-Pruefung | Generierte Konfiguration automatisiert geprueft | GUI-Authentifizierung, Laufzeit und Speicherverhalten offen |
| DTB mit 256 MiB | `evaluate-built.sh` mit `dtc` | Evaluator-Fixture bestanden | Reale DTB nach dem Kernelbau pruefen |
| ARMv5-Userland | `evaluate-built.sh --qemu` | Evaluator-Fixture bestanden | Reale Binaries und Bibliotheken in WSL testen |
| Syncthing `GOARM=5` | Build-Pruefung und optional `go version -m` | Builder-Pruefung vorhanden | Reale optionale Binary noch bauen und pruefen |
| Reproduzierbarer Build | Zwei unabhängige Builds und Hash-Vergleich | Offen | Buildzeit und Downloadaufwand einplanen |
| Kirkwood-Kernel- und Board-Boot | Kein passendes Mainline-QEMU-Board | Nicht durch QEMU belegt | Hardware oder ein separat zu entwickelndes Boardmodell |
| LAN, SATA-Port-Multiplier und vier Bays | Keine belastbare Simulation vorhanden | Offen | Hardwaretest erforderlich |
| Luefter, LEDs, RTC und Poweroff | qcontrol-Mocks nur fuer Skriptlogik | Teilweise automatisiert | Hardwaretest erforderlich |
| Flash-Layout und TFTP-Recovery | Keine Schreibzugriffe in Tests | Offen | Hardwaretest mit Backups erforderlich |

## Verbindliche Reihenfolge

1. **Stufe 1:** Kritische uImage- und Formatprobleme schließen.
2. **Stufen 2 bis 6:** Installation, echte Builds, Artefakt- und Userland-Tests, Fehlerfälle, Security und Reproduzierbarkeit nacheinander bestehen.
3. **Stufe 7:** Matrix und Testprotokoll vervollständigen, den In-place-Upgrade-Pfad softwareseitig nachweisen und schriftliches Go einer zweiten Person einholen.
4. **Stufe 8:** Erst danach die optionale Hardwareanleitung mit ausschliesslicher Testplatte und vorbereitetem Recovery-Weg beginnen; für eine Release-Freigabe zusätzlich In-place-Upgrade und Rollback in Abschnitt 8.5 nachweisen.
