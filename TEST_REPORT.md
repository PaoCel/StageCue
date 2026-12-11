# Test report

11 dicembre 2026, Europe/Rome. Mac Mini per la compilazione (macOS 27.0.1, Xcode 27.2, 16 GB). MacBook Air M1 8 GB per l'avvio.

## Automatici

`xcodebuild test` sul Mini, Debug arm64: **10 test, 0 errori** (11:32). Coprono GO, stop che ignora un commit tardivo, nero che lascia la musica, scena senza cue che non tocca audio né video, checklist che non blocca GO, segnaposto non armabile, migrazione da schema 1, percorsi, seed di Voci del Natale (36 cue, 22 scene, 8 senza cue).

`StageCue --engine-self-test` sull'Air, binario Release: **OK**.

`StageCue --preflight` sulla cartella `REGIA 11-12 FINALE`: **27 file presenti, 0 blocchi**, solo avvisi di cose da confermare. Exit 0.

## App

Release arm64 in `build/StageCue.app`, firmata ad hoc sull'Air. All'avvio è in primo piano, una finestra «StageCue», pid vivo. Poi è stata chiusa.

## Media, 11 dicembre 2026 circa 11:45 Europe/Rome

La cartella collegata era `05 Proiezioni serata 11-12`, un livello sopra i file. Il controllo cercava i nomi solo lì e segnava assenti anche file presenti in `REGIA 11-12 FINALE`. Ora il progetto usa `Voci del Natale – Regia` e, se il percorso preciso manca, prende il file vero nella cartella definitiva (non l'archivio superato, se esiste la copia finale).

Preflight sulla cartella che risultava sbagliata e sull'intera cartella dello spettacolo: 27 file, 0 blocchi. In app: «27 pronti, 0 da vedere», «Nessun blocco». Prova senza proiettore: P010 in onda, pannello Palco su S01, scena successiva S02 con audio e video invariati.

P200 non è in scaletta v3. L'unico file è `ARCHIVIO v1 (superati)/P200_OPZ_stella-fissa_Nato-e-Gesu_DA-CONFERMARE.mp4`, sostituito da P205 e P206, che risultano presenti. Non è stato creato nessun file.

## Non eseguito

HDMI, audio di sala, disconnessione del cavo, soak di due ore, Gate C. Non è pronto live finché Paolo non fa il collaudo in sala. Il lettore HTML resta la riserva.
