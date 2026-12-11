# StageCue

Offline macOS console for running a live show: one GO, a private desk, and a black projector output. The first project is Voci del Natale. Media stays on your disk.

English: open the app, link the media folder, check the projector and the sound output, then start. Space is GO. N is black. Esc stops everything. The stage panel advances scenes without touching picture or sound. Checklists never block GO.

## Avvio

Serve macOS 14, Apple silicon. Nessun login.

```bash
scripts/test.sh
scripts/build-release.sh
open build/DerivedData/Build/Products/Release/StageCue.app
```

Collega la cartella dei file (per Voci del Natale: `REGIA 11-12 FINALE`, nomi originali). Lo spettacolo è in `Show.json`. Le scene, i promemoria e le indicazioni di palco stanno nello stesso file e si modificano nell'editor.

`StageCue.app/Contents/MacOS/StageCue --engine-self-test` controlla il motore senza aprire finestre. `--preflight /percorso/cartella` controlla i file del progetto incluso.

Il collaudo con proiettore e impianto non è incluso in questa build: vedi `TEST_REPORT.md`.
