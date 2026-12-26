# Evaluierungsmatrix

Die Matrix trennt automatisiert nachgewiesene Eigenschaften von Pruefungen, die erst mit echten Build-Artefakten oder Hardware aussagekraeftig werden.

| Anforderung | Pruefung ohne NAS | Aktueller Nachweis | Verbleibende Grenze |
|---|---|---|---|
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

## Empfohlene Reihenfolge

1. Cross-Build in WSL2 durchfuehren und Fehler als konkrete Build-Befunde dokumentieren.
2. `evaluate-built.sh` ohne und anschliessend mit `--qemu` gegen dasselbe Labor ausfuehren.
3. Ergebnisse und Abweichungen in dieser Matrix ergänzen.
4. Erst danach die manuelle Hardwareanleitung mit ausschliesslicher Testplatte und vorbereitetem Recovery-Weg beginnen.
