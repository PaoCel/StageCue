# Test report

11 dicembre 2026, Europe/Rome. Mac Mini per la compilazione (macOS 27.0.1, Xcode 27.2, 16 GB). MacBook Air M1 8 GB per l'avvio.

## Automatici

`xcodebuild test` sul Mini, Debug arm64: **10 test, 0 errori** (11:32). Coprono GO, stop che ignora un commit tardivo, nero che lascia la musica, scena senza cue che non tocca audio né video, checklist che non blocca GO, segnaposto non armabile, migrazione da schema 1, percorsi, seed di Voci del Natale (36 cue, 22 scene, 8 senza cue).

`StageCue --engine-self-test` sull'Air, binario Release: **OK**.

`StageCue --preflight` sulla cartella `REGIA 11-12 FINALE`: **27 file presenti, 0 blocchi**, solo avvisi di cose da confermare. Exit 0.

## App

Release arm64 in `build/StageCue.app`, firmata ad hoc sull'Air. All'avvio è in primo piano, una finestra «StageCue», pid vivo. Poi è stata chiusa.

## Non eseguito

HDMI, audio di sala, disconnessione del cavo, soak di due ore, Gate C. Non è pronto live finché Paolo non fa il collaudo in sala. Il lettore HTML resta la riserva.
