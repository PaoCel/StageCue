# Decisioni

- App nativa SwiftUI / AppKit / AVFoundation, macOS 14, arm64, senza pacchetti esterni e senza sandbox: la cartella media è scelta in locale e i percorsi nel progetto restano relativi.
- Il motore cue e l'avanzamento scena sono comandi diversi. La scena non emette effetti sul player. GO non legge la checklist.
- Musica ed effetti usano AVPlayer, non AVAudioPlayer, così i file non vengono caricati per intero.
- Due AVPlayerLayer condividono lo stesso AVPlayer per la scrivania e il proiettore. Il cue successivo è una miniatura ferma.
- Schema 2 aggiunge `scenes`. Un file schema 1 si apre con scene vuote e diventa 2 al salvataggio. Le chiavi sconosciute in cima al JSON, e dentro cue e scene, vengono riscritte.
- Le indicazioni di palco stanno nel progetto, importate dal copione tecnico v3 e dal copione originale. Dove i due testi non coincidono, `needsConfirmation` è vero. Non ci sono quantità inventate.
- P1 (inventario stampabile, responsabilità) e P2 (companion in rete) non sono in questa build. I tipi `RunSheet` e `CompanionSnapshot` restano nel modello, senza UI e senza socket.
- Firma ad hoc. Nessuna notarizzazione.
- Build Release verificata sul Mac Mini (16 GB) perché il MacBook Air ha 8 GB.
