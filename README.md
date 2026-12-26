# qnap_alternative_firmware

Experimenteller Buildroot-Generator und eine deutsche Anleitung für ein alternatives MicroNAS auf dem **QNAP TS-410 mit Marvell 88F6281/ARMv5**. Das Projekt ist nicht für TS-410U, TS-419P+ oder andere 6282-Modelle geeignet.

## Inhalt

- [`build-ts410-micronas.sh`](build-ts410-micronas.sh): Builder in Version 0.3.0
- [`docs/ts410-micronas-build-and-hardware-test.md`](docs/ts410-micronas-build-and-hardware-test.md): Build-, Backup-, Installations-, Test- und Recovery-Anleitung
- [`scripts/wsl-install.sh`](scripts/wsl-install.sh): optionale Installation der WSL2-/Build-Abhängigkeiten
- [`scripts/test-wsl.sh`](scripts/test-wsl.sh): temporäre Builder-, Konfigurations- und Hardware-Mock-Tests
- [`scripts/evaluate-built.sh`](scripts/evaluate-built.sh): Evaluation realer Build-Artefakte, optional mit ARM-Userland-Tests
- [`docs/wsl-testing.md`](docs/wsl-testing.md): WSL2-Anleitung und Simulationsgrenzen
- [`docs/evaluation-matrix.md`](docs/evaluation-matrix.md): nachgewiesene und offene Evaluierungspunkte

Die beiden ursprünglichen Canvas stammen aus diesem [Mistral-Chat](https://chat.mistral.ai/work/396aba73-bc8a-4ea3-9705-b1fa9b46a909). Ihre Inhalte wurden unverändert übernommen; nur der Builder wurde von `.txt` in den in der Anleitung vorgesehenen Dateinamen `.sh` umbenannt. Sein SHA256 ist `c1333d6e0296fbfefcdd147a3061c96753dcf11de8389c4547b61a829aa01197`.

## Wichtiger Status

Es gibt noch **kein geprüftes oder freigegebenes Flash-Image**. Ein echter Cross-Build, das Anwenden der qcontrol-Patches und ein Test auf einem physischen TS-410 stehen noch aus. Das Projekt nicht produktiv und nicht direkt im Internet betreiben.

Vor einem Hardwaretest unbedingt die vollständige Anleitung lesen. Daten- und MTD-Backups sowie ein vorbereiteter TFTP-Rückweg sind Pflicht.

## WSL2-Installation und Tests

```sh
bash scripts/wsl-install.sh --check
bash scripts/wsl-install.sh --install
bash scripts/test-wsl.sh
```

`--install` verwendet `sudo apt-get`; `--check` und der Test-Runner installieren nichts. Die Tests erzeugen ihr Projekt und ihre SSH-Schlüssel nur in temporären Verzeichnissen und verwenden keine echte NAS-Hardware.

Nach einem echten Build wird das Labor statisch und optional mit ARM-Userland-Tests evaluiert:

```sh
bash scripts/evaluate-built.sh ./ts410-lab
bash scripts/evaluate-built.sh ./ts410-lab --qemu
```

Details und die Grenzen stehen in der [WSL2-Anleitung](docs/wsl-testing.md) und der [Evaluierungsmatrix](docs/evaluation-matrix.md).
