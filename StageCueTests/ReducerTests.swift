import XCTest
import StageCueKit

final class ReducerTests: XCTestCase {
    func testSelfTest() {
        XCTAssertEqual(EngineSelfTest.run(), 0)
    }

    func testSceneAdvanceDoesNotTouchPlayback() {
        let show = fixture()
        var session = ShowSession.opening(show)
        session.phase = .live
        session.armedCueID = "A"
        session.visual = .playing(cueID: "A")
        session.music = .playing(cueID: "M")
        session.effect = .playing(cueID: "E")
        let result = ShowReducer.reduce(show: show, session: session, command: .advanceScene)
        XCTAssertTrue(result.effects.isEmpty)
        XCTAssertEqual(result.session.visual, session.visual)
        XCTAssertEqual(result.session.music, session.music)
        XCTAssertEqual(result.session.effect, session.effect)
        XCTAssertEqual(result.session.armedCueID, "A")
        XCTAssertEqual(result.session.sceneIndex, 1)
        XCTAssertTrue(show.scenes[1].cueIDs.isEmpty)
    }

    func testChecklistNeverBlocksGo() {
        let show = fixture()
        var session = ShowSession.opening(show)
        session.phase = .live
        session.armedCueID = "A"
        session.sceneIndex = 1
        let result = ShowReducer.reduce(show: show, session: session, command: .go, token: UUID())
        XCTAssertEqual(result.effects.count, 1)
        if case .perform(let id, _) = result.effects[0] {
            XCTAssertEqual(id, "A")
        } else {
            XCTFail("manca perform")
        }
    }

    func testFailureKeepsArmedCue() {
        let show = fixture()
        var session = ShowSession.opening(show)
        session.phase = .live
        session.armedCueID = "A"
        session.visual = .black
        let going = ShowReducer.reduce(show: show, session: session, command: .go, token: UUID())
        let token = try! XCTUnwrap(going.session.commit?.token)
        let failed = ShowReducer.reduce(show: show, session: going.session, command: .commitFailed(token, "assente"), token: UUID())
        XCTAssertEqual(failed.session.armedCueID, "A")
        XCTAssertNil(failed.session.commit)
        XCTAssertEqual(failed.session.visual, .black)
    }

    func testStopIgnoresLateCommit() {
        let show = fixture()
        var session = ShowSession.opening(show)
        session.phase = .live
        session.armedCueID = "B"
        session.music = .playing(cueID: "M")
        let going = ShowReducer.reduce(show: show, session: session, command: .go, token: UUID())
        let token = try! XCTUnwrap(going.session.commit?.token)
        let stopped = ShowReducer.reduce(show: show, session: going.session, command: .stopAll, token: UUID())
        let late = ShowReducer.reduce(show: show, session: stopped.session, command: .commitSucceeded(token), token: UUID())
        XCTAssertEqual(late.session.visual, .black)
        XCTAssertEqual(late.session.music, .idle)
        XCTAssertEqual(late.session.armedCueID, "B")
    }

    func testBlackKeepsIndependentAudio() {
        let show = fixture()
        var session = ShowSession.opening(show)
        session.phase = .live
        session.music = .playing(cueID: "M")
        session.visual = .playing(cueID: "A")
        let result = ShowReducer.reduce(show: show, session: session, command: .black, token: UUID())
        XCTAssertEqual(result.session.visual, .black)
        XCTAssertEqual(result.session.music, .playing(cueID: "M"))
        XCTAssertEqual(result.session.armedCueID, session.armedCueID)
    }

    func testPlaceholderCannotArm() {
        let show = fixture()
        var session = ShowSession.opening(show)
        let result = ShowReducer.reduce(show: show, session: session, command: .arm("P"), token: UUID())
        XCTAssertNil(result.session.armedCueID)
        XCTAssertTrue(result.effects.isEmpty)
    }

    func testSeedScenes() throws {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "StageCueApp/Resources/VociDelNatale.json")
        let stored = try ShowStore.load(data: Data(contentsOf: url))
        let show = stored.document
        XCTAssertEqual(show.schemaVersion, 2)
        XCTAssertEqual(show.cues.count, 36)
        XCTAssertGreaterThanOrEqual(show.scenes.count, 20)
        XCTAssertTrue(show.scenes.contains { $0.cueIDs.isEmpty })
        XCTAssertTrue(show.scenes.contains { $0.needsConfirmation && !$0.confirmationNote.isEmpty })
        let ids = Set(show.cues.map(\.id))
        for scene in show.scenes {
            for cueID in scene.cueIDs {
                XCTAssertTrue(ids.contains(cueID), cueID)
            }
        }
        let placeholder = try XCTUnwrap(show.cue("P180"))
        XCTAssertFalse(placeholder.enabled)
        XCTAssertEqual(placeholder.availability, .placeholder)
        XCTAssertTrue(show.operatorDecisions.allSatisfy { $0.status == .unconfirmed })
        XCTAssertTrue(show.scenes.flatMap(\.props).allSatisfy { $0.quantity == nil })
        var session = ShowSession.opening(show)
        session.phase = .live
        session.visual = .playing(cueID: "P010")
        session.music = .playing(cueID: "P210")
        let empty = try XCTUnwrap(show.scenes.first { $0.cueIDs.isEmpty })
        session.sceneIndex = show.scenes.firstIndex { $0.id == empty.id }! - 1
        let moved = ShowReducer.reduce(show: show, session: session, command: .advanceScene)
        XCTAssertEqual(moved.session.music, .playing(cueID: "P210"))
        XCTAssertEqual(moved.session.visual, .playing(cueID: "P010"))
        XCTAssertTrue(moved.effects.isEmpty)
    }

    func testVersionOneGainsScenes() throws {
        let json = """
        {"schemaVersion":1,"title":"Vecchio","mediaRootHint":"Media","settings":{"masterGain":0.5,"outputAspectRatio":"16:9","startBlack":true,"audioRoute":"systemDefault"},"cues":[{"id":"A","section":"S","title":"Nero","trigger":"Ora","stopHint":"","enabled":true,"availability":"normal","notes":"","visual":{"action":"black","endPolicy":"manual","gain":0,"transitionSeconds":0},"audio":[]}],"operatorDecisions":[],"futureFeature":{"on":false}}
        """
        let stored = try ShowStore.load(data: Data(json.utf8))
        XCTAssertEqual(stored.document.schemaVersion, 2)
        XCTAssertTrue(stored.document.scenes.isEmpty)
        let data = try ShowStore.encode(stored)
        let raw = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let future = raw["futureFeature"] as? [String: Any]
        XCTAssertEqual(future?["on"] as? Bool, false)
        let again = try ShowStore.load(data: data)
        XCTAssertEqual(again.document.cues[0].visual.gain, 0)
        XCTAssertEqual(again.document.cues[0].visual.transitionSeconds, 0)
    }

    func testDoesNotRearmThePassageOnAir() {
        let show = fixture()
        var session = ShowSession.opening(show)
        session.phase = .live
        session.selectedCueID = "A"
        session.armedCueID = "B"
        session.visual = .playing(cueID: "A")
        let result = ShowReducer.reduce(show: show, session: session, command: .armSelected)
        XCTAssertEqual(result.session.armedCueID, "B")
        XCTAssertEqual(result.session.visual, .playing(cueID: "A"))
        XCTAssertTrue(result.effects.isEmpty)
    }

    func testMasterGainBoostsPastUnity() {
        let show = fixture()
        let unity = ShowReducer.reduce(show: show, session: .opening(show), command: .setMasterGain(MasterGain.unity))
        XCTAssertEqual(unity.session.masterGain, 1)
        let boosted = ShowReducer.reduce(show: show, session: unity.session, command: .setMasterGain(MasterGain.maximum))
        XCTAssertEqual(boosted.session.masterGain, 1.5)
        let capped = ShowReducer.reduce(show: show, session: boosted.session, command: .setMasterGain(3))
        XCTAssertEqual(capped.session.masterGain, MasterGain.maximum)
    }

    func testPathRules() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "stagecue-path-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "ciao è.png")
        try Data([0x89]).write(to: file)
        XCTAssertEqual(try PathResolver.resolve(relative: "ciao è.png", root: root).get().lastPathComponent, "ciao è.png")
        XCTAssertEqual(PathResolver.resolve(relative: "../segreto", root: root), .failure(.traversal))
        XCTAssertEqual(PathResolver.resolve(relative: "/tmp/x", root: root), .failure(.absolute))
        let finale = root.appending(path: "REGIA 11-12 FINALE", directoryHint: .isDirectory)
        let archive = root.appending(path: "ARCHIVIO v1 (superati)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: finale, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        try Data([0x01]).write(to: finale.appending(path: "P211_venite-fedeli_strofa-1.png"))
        try Data([0x02]).write(to: archive.appending(path: "P211_venite-fedeli_strofa-1.png"))
        try Data([0x03]).write(to: archive.appending(path: "P200_OPZ_stella-fissa_Nato-e-Gesu_DA-CONFERMARE.mp4"))
        let found = try PathResolver.resolve(relative: "P211_venite-fedeli_strofa-1.png", root: root).get()
        XCTAssertTrue(found.path.contains("REGIA 11-12 FINALE"))
        let archived = try PathResolver.resolve(relative: "P200_OPZ_stella-fissa_Nato-e-Gesu_DA-CONFERMARE.mp4", root: root).get()
        XCTAssertTrue(archived.path.contains("ARCHIVIO"))
        XCTAssertEqual(PathResolver.resolve(relative: "P999_inesistente.mp4", root: root), .failure(.missing))
        try? FileManager.default.removeItem(at: root)
    }

    private func fixture() -> ShowDocument {
        func black(_ id: String) -> Cue {
            Cue(id: id, section: "S", title: id, trigger: id, enabled: true, availability: .normal,
                visual: VisualAction(action: .black, endPolicy: .manual, gain: 0, transitionSeconds: 0))
        }
        var placeholder = black("P")
        placeholder.availability = .placeholder
        placeholder.enabled = false
        return ShowDocument(
            title: "F",
            mediaRootHint: "M",
            settings: ShowSettings(masterGain: 0.7, outputAspectRatio: "16:9", startBlack: true, audioRoute: "systemDefault"),
            cues: [black("A"), black("B"), placeholder],
            scenes: [
                Scene(id: "S1", title: "Uno", sceneDescription: "", cueIDs: ["A"]),
                Scene(id: "S2", title: "Vuota", sceneDescription: "", checklist: [ChecklistItem(id: "c", text: "Luci")]),
                Scene(id: "S3", title: "Tre", sceneDescription: "", cueIDs: ["B"])
            ]
        )
    }
}
