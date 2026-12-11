# Roadmap

Stati: TODO | IN_PROGRESS | BLOCKED | TESTING | DONE.

| ID | Priorità | Risultato | Stato | Evidenza |
|---|---|---|---|---|
| M0–M2 | P0 | Motore, console, preflight, editor, progetto Voci del Natale | DONE | `xcodebuild test` sul Mac Mini, 10 test, 11 dic 2026 |
| M2 scena | P0 | Scene, pannello palco, checklist che non blocca GO, import dai copioni con lacune segnate, salvataggio nel progetto | DONE | `ReducerTests`, seed `VociDelNatale.json` schema 2 |
| M3.1 | P0 | Soak 2 ore e profilo M1 | TODO | Non eseguito |
| M3.2 | P0 | Release arm64 e guida | DONE | `scripts/build-release.sh`, `GUIDA_OPERATORE.md` |
| M3.3 | P0 | Collaudo HDMI e impianto | TODO | Solo Paolo, in sala |
| M4 | P1 | Inventario, responsabilità, scaletta stampata | TODO | Modello `RunSheet` soltanto |
| M5 | P2 | Companion iPad/iPhone | TODO | Nessun servizio di rete |

Gate A e B: test automatici verdi e app Release che apre il seed. Gate C (pronto live) non è raggiunto: manca la prova fisica.
