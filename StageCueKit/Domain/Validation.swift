import Foundation

public enum IssueSeverity: String, Equatable, Sendable {
    case blocking, warning
}

public struct PreflightIssue: Equatable, Sendable, Identifiable {
    public var id: String
    public var severity: IssueSeverity
    public var cueID: String?
    public var message: String

    public init(id: String, severity: IssueSeverity, cueID: String? = nil, message: String) {
        self.id = id
        self.severity = severity
        self.cueID = cueID
        self.message = message
    }
}

public enum ShowValidator {
    public static func validate(_ show: ShowDocument) -> [PreflightIssue] {
        var issues: [PreflightIssue] = []
        if show.openedNewerSchema {
            issues.append(PreflightIssue(
                id: "schema-newer",
                severity: .blocking,
                message: "Il progetto è di una versione più nuova. Aprilo in sola lettura e non sovrascriverlo con questa build."
            ))
        }
        var seen = Set<String>()
        for cue in show.cues {
            if !seen.insert(cue.id).inserted {
                issues.append(PreflightIssue(id: "dup-\(cue.id)", severity: .blocking, cueID: cue.id, message: "ID cue duplicato: \(cue.id)."))
            }
            if cue.availability == .placeholder && cue.enabled {
                issues.append(PreflightIssue(id: "ph-\(cue.id)", severity: .blocking, cueID: cue.id, message: "\(cue.id) è un segnaposto e non può essere attivo."))
            }
            if cue.visual.action == .image && cue.visual.endPolicy != .manual {
                issues.append(PreflightIssue(id: "img-\(cue.id)", severity: .blocking, cueID: cue.id, message: "\(cue.id): un'immagine resta finché non cambi cue."))
            }
            if (cue.visual.action == .image || cue.visual.action == .video) && (cue.visual.file ?? "").isEmpty {
                issues.append(PreflightIssue(id: "file-\(cue.id)", severity: .blocking, cueID: cue.id, message: "\(cue.id) non ha un file."))
            }
            if cue.visual.action == .keep || cue.visual.action == .black {
                if cue.visual.file != nil || cue.visual.backupFile != nil {
                    issues.append(PreflightIssue(id: "nofile-\(cue.id)", severity: .warning, cueID: cue.id, message: "\(cue.id) non dovrebbe nominare un file."))
                }
            }
            for action in cue.audio where action.action == .play {
                if (action.file ?? "").isEmpty || action.gain == nil || action.loop == nil {
                    issues.append(PreflightIssue(id: "aud-\(cue.id)-\(action.channel.rawValue)", severity: .blocking, cueID: cue.id, message: "\(cue.id): l'audio «play» è incompleto."))
                }
            }
        }
        var sceneIDs = Set<String>()
        let cueIDs = Set(show.cues.map(\.id))
        for scene in show.scenes {
            if !sceneIDs.insert(scene.id).inserted {
                issues.append(PreflightIssue(id: "sdup-\(scene.id)", severity: .blocking, message: "ID scena duplicato: \(scene.id)."))
            }
            for cueID in scene.cueIDs where !cueIDs.contains(cueID) {
                issues.append(PreflightIssue(id: "missing-cue-\(scene.id)-\(cueID)", severity: .blocking, cueID: cueID, message: "La scena \(scene.id) indica \(cueID), che non è nella scaletta."))
            }
            if scene.needsConfirmation {
                issues.append(PreflightIssue(
                    id: "confirm-\(scene.id)",
                    severity: .warning,
                    message: "\(scene.title): da confermare. \(scene.confirmationNote)"
                ))
            }
        }
        for decision in show.operatorDecisions where decision.status == .unconfirmed {
            issues.append(PreflightIssue(id: "decision-\(decision.id)", severity: .warning, message: "\(decision.id): \(decision.text)"))
        }
        return issues
    }
}

public struct MediaFinding: Equatable, Sendable, Identifiable {
    public var id: String { cueID + ":" + file }
    public var cueID: String
    public var file: String
    public var role: String
    public var ok: Bool
    public var detail: String
}

public enum MediaInspector {
    public static func findings(show: ShowDocument, root: URL?) -> [MediaFinding] {
        guard let root else { return [] }
        var rows: [MediaFinding] = []
        for cue in show.cues {
            if let file = cue.visual.file {
                rows.append(inspect(cueID: cue.id, file: file, role: "video/immagine", root: root))
            }
            if let file = cue.visual.backupFile {
                rows.append(inspect(cueID: cue.id, file: file, role: "riserva", root: root))
            }
            for action in cue.audio where action.action == .play {
                if let file = action.file {
                    rows.append(inspect(cueID: cue.id, file: file, role: "audio", root: root))
                }
            }
        }
        return rows
    }

    public static func issues(show: ShowDocument, findings: [MediaFinding], excluded: Set<String>) -> [PreflightIssue] {
        var issues: [PreflightIssue] = []
        for row in findings where !row.ok {
            let cue = show.cue(row.cueID)
            let required = cue?.enabled == true && cue?.availability != .placeholder && row.role != "riserva"
            let severity: IssueSeverity = (required && !excluded.contains(row.cueID)) ? .blocking : .warning
            issues.append(PreflightIssue(
                id: "media-\(row.cueID)-\(row.role)",
                severity: severity,
                cueID: row.cueID,
                message: "\(row.cueID): \(row.detail)"
            ))
        }
        return issues
    }

    private static func inspect(cueID: String, file: String, role: String, root: URL) -> MediaFinding {
        switch PathResolver.resolve(relative: file, root: root) {
        case .failure(let error):
            return MediaFinding(cueID: cueID, file: file, role: role, ok: false, detail: error.operatorMessage)
        case .success(let url):
            if FileManager.default.isReadableFile(atPath: url.path) {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if size == 0 {
                    return MediaFinding(cueID: cueID, file: file, role: role, ok: false, detail: "File vuoto.")
                }
                return MediaFinding(cueID: cueID, file: file, role: role, ok: true, detail: "Presente.")
            }
            return MediaFinding(cueID: cueID, file: file, role: role, ok: false, detail: "File non leggibile.")
        }
    }
}
