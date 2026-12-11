import Foundation

public enum EngineSelfTest {
    public static func run() -> Int {
        var failures: [String] = []
        let show = sample()
        var session = ShowSession.opening(show)
        let live = ShowReducer.reduce(show: show, session: session, command: .beginLive(rehearsal: true), token: UUID())
        session = live.session
        check(session.visual == .black, "parte dal nero", &failures)
        check(session.armedCueID == "A", "arma il primo cue", &failures)
        check(live.effects.contains { if case .stopAll = $0 { return true }; return false }, "silenzio iniziale", &failures)

        session.music = .playing(cueID: "M")
        session.effect = .playing(cueID: "E")
        session.visual = .playing(cueID: "A")
        let before = session
        let advanced = ShowReducer.reduce(show: show, session: session, command: .advanceScene, token: UUID())
        check(advanced.effects.isEmpty, "la scena non produce effetti", &failures)
        check(advanced.session.visual == before.visual, "la scena non cambia il video", &failures)
        check(advanced.session.music == before.music, "la scena non cambia la musica", &failures)
        check(advanced.session.effect == before.effect, "la scena non cambia l'effetto", &failures)
        check(advanced.session.armedCueID == before.armedCueID, "la scena non cambia il cue armato", &failures)
        check(advanced.session.sceneIndex == 1, "avanza anche senza cue", &failures)
        check(show.scenes[1].cueIDs.isEmpty, "la scena di mezzo non ha media", &failures)

        var blocked = advanced.session
        blocked.checkedItemIDs = []
        let still = ShowReducer.reduce(show: show, session: blocked, command: .go, token: UUID())
        check(still.effects.contains { if case .perform = $0 { return true }; return false }, "la checklist non blocca GO", &failures)
        let commitToken = still.session.commit?.token ?? UUID()
        let failed = ShowReducer.reduce(show: show, session: still.session, command: .commitFailed(commitToken, "file assente"), token: UUID())
        check(failed.session.commit == nil, "il fallimento chiude il commit", &failures)
        check(failed.session.armedCueID == "A", "il cue armato resta quello di prima", &failures)
        check(failed.session.visual == .playing(cueID: "A"), "il fallimento ripristina l'immagine", &failures)

        var playing = ShowSession.opening(show)
        playing.phase = .live
        playing.armedCueID = "C"
        playing.music = .playing(cueID: "M")
        let goC = ShowReducer.reduce(show: show, session: playing, command: .go, token: UUID())
        let done = ShowReducer.reduce(show: show, session: goC.session, command: .commitSucceeded(goC.session.commit!.token), token: UUID())
        check(done.session.music == .playing(cueID: "M"), "il keep lascia la musica", &failures)
        check(done.session.visual == .playing(cueID: "C"), "la slide va in onda", &failures)

        var ending = done.session
        ending.playbackToken = UUID()
        let stale = ShowReducer.reduce(show: show, session: ending, command: .mediaEnded(UUID(), "A"), token: UUID())
        check(stale.session.armedCueID == ending.armedCueID, "un fine vecchio non sposta il puntatore", &failures)
        check(stale.session.visual == ending.visual, "un fine vecchio non cambia l'immagine", &failures)

        let stopped = ShowReducer.reduce(show: show, session: done.session, command: .stopAll, token: UUID())
        check(stopped.session.music == .idle && stopped.session.visual == .black, "stop spegne tutto", &failures)
        let late = ShowReducer.reduce(show: show, session: stopped.session, command: .commitSucceeded(goC.session.commit!.token), token: UUID())
        check(late.session.visual == .black, "un commit tardivo dopo stop è ignorato", &failures)

        let sheet = RunSheetBuilder.make(show: show)
        check(sheet.rows.count == 3, "la scaletta ha le scene", &failures)
        let snapshot = CompanionSnapshotBuilder.make(show: show, session: advanced.session, revision: 1)
        check(snapshot.currentSceneID == "S2", "lo snapshot segue la scena", &failures)

        if failures.isEmpty {
            print("STAGECUE SELF-TEST OK")
            return 0
        }
        for failure in failures { print("FAIL \(failure)") }
        return 1
    }

    private static func check(_ condition: Bool, _ label: String, _ failures: inout [String]) {
        if !condition { failures.append(label) }
    }

    private static func sample() -> ShowDocument {
        func black(_ id: String, _ title: String) -> Cue {
            Cue(id: id, section: "Prova", title: title, trigger: title, enabled: true, availability: .normal,
                visual: VisualAction(action: .black, endPolicy: .manual, gain: 0, transitionSeconds: 0))
        }
        var slide = black("C", "Slide")
        slide.visual = VisualAction(action: .image, endPolicy: .manual, gain: 0, transitionSeconds: 0, file: "slide.png")
        return ShowDocument(
            title: "Prova",
            mediaRootHint: "Fixtures",
            settings: ShowSettings(masterGain: 0.7, outputAspectRatio: "16:9", startBlack: true, audioRoute: "systemDefault"),
            cues: [black("A", "Apertura"), black("B", "Nero"), slide],
            scenes: [
                Scene(id: "S1", title: "Con media", sceneDescription: "", cueIDs: ["A"]),
                Scene(id: "S2", title: "Senza media", sceneDescription: "Passaggio di palco.", checklist: [ChecklistItem(id: "k", text: "Luci")]),
                Scene(id: "S3", title: "Dopo", sceneDescription: "", cueIDs: ["B", "C"])
            ]
        )
    }
}
