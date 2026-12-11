import Foundation

/// Istantanea che un companion di palco potrebbe leggere. Nessun trasporto di rete in questa versione.
public struct CompanionSnapshot: Codable, Equatable, Sendable {
    public var showTitle: String
    public var sceneIndex: Int
    public var sceneCount: Int
    public var currentSceneID: String?
    public var nextSceneID: String?
    public var currentTitle: String?
    public var nextTitle: String?
    public var checklist: [ChecklistItem]
    public var checkedItemIDs: [String]
    public var armedCueID: String?
    public var revision: Int

    public init(
        showTitle: String,
        sceneIndex: Int,
        sceneCount: Int,
        currentSceneID: String?,
        nextSceneID: String?,
        currentTitle: String?,
        nextTitle: String?,
        checklist: [ChecklistItem],
        checkedItemIDs: [String],
        armedCueID: String?,
        revision: Int
    ) {
        self.showTitle = showTitle
        self.sceneIndex = sceneIndex
        self.sceneCount = sceneCount
        self.currentSceneID = currentSceneID
        self.nextSceneID = nextSceneID
        self.currentTitle = currentTitle
        self.nextTitle = nextTitle
        self.checklist = checklist
        self.checkedItemIDs = checkedItemIDs
        self.armedCueID = armedCueID
        self.revision = revision
    }
}

public enum CompanionError: Error, Equatable, Sendable {
    case notInThisVersion
}

public protocol StageCompanionTransport: AnyObject, Sendable {
    func publish(_ snapshot: CompanionSnapshot) async throws
}

public final class UnavailableCompanionTransport: StageCompanionTransport, @unchecked Sendable {
    public init() {}
    public func publish(_ snapshot: CompanionSnapshot) async throws {
        throw CompanionError.notInThisVersion
    }
}

public enum CompanionSnapshotBuilder {
    public static func make(show: ShowDocument, session: ShowSession, revision: Int) -> CompanionSnapshot {
        let current = show.scenes.indices.contains(session.sceneIndex) ? show.scenes[session.sceneIndex] : nil
        let nextIndex = session.sceneIndex + 1
        let next = show.scenes.indices.contains(nextIndex) ? show.scenes[nextIndex] : nil
        return CompanionSnapshot(
            showTitle: show.title,
            sceneIndex: session.sceneIndex,
            sceneCount: show.scenes.count,
            currentSceneID: current?.id,
            nextSceneID: next?.id,
            currentTitle: current?.title,
            nextTitle: next?.title,
            checklist: current?.checklist ?? [],
            checkedItemIDs: session.checkedItemIDs.sorted(),
            armedCueID: session.armedCueID,
            revision: revision
        )
    }
}
