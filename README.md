# qnap_alternativr_firmware

Experimenteller Buildroot-Generator und eine deutsche Anleitung für ein alternatives MicroNAS auf dem **QNAP TS-410 mit Marvell 88F6281/ARMv5**. Das Projekt ist nicht für TS-410U, TS-419P+ oder andere 6282-Modelle geeignet.

## Inhalt

- [`build-ts410-micronas.sh`](build-ts410-micronas.sh): Builder in Version 0.3.0
- [`docs/ts410-micronas-build-and-hardware-test.md`](docs/ts410-micronas-build-and-hardware-test.md): Build-, Backup-, Installations-, Test- und Recovery-Anleitung

Die beiden Canvas stammen aus diesem [Mistral-Chat](https://chat.mistral.ai/work/396aba73-bc8a-4ea3-9705-b1fa9b46a909). Ihre Inhalte wurden unverändert übernommen; nur der Builder wurde von `.txt` in den in der Anleitung vorgesehenen Dateinamen `.sh` umbenannt. Sein SHA256 ist `c1333d6e0296fbfefcdd147a3061c96753dcf11de8389c4547b61a829aa01197`.

## Wichtiger Status

Es gibt noch **kein geprüftes oder freigegebenes Flash-Image**. Ein echter Cross-Build, das Anwenden der qcontrol-Patches und ein Test auf einem physischen TS-410 stehen noch aus. Das Projekt nicht produktiv und nicht direkt im Internet betreiben.

Vor einem Hardwaretest unbedingt die vollständige Anleitung lesen. Daten- und MTD-Backups sowie ein vorbereiteter TFTP-Rückweg sind Pflicht.

## Statische Projektprüfung

```sh
bash ./build-ts410-micronas.sh init ./ts410-lab
bash ./build-ts410-micronas.sh check ./ts410-lab
```

Diese Prüfung ersetzt weder das Kompilieren noch einen Hardwaretest. Build und optionale Syncthing-Erzeugung sind in der verlinkten Anleitung beschrieben.
