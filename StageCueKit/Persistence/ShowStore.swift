import Foundation

public struct StoredShow: Equatable {
    public var document: ShowDocument
    public var topLevelExtras: Data
    public var cueExtras: [String: Data]
    public var sceneExtras: [String: Data]

    public init(document: ShowDocument, topLevelExtras: Data = Data("{}".utf8), cueExtras: [String: Data] = [:], sceneExtras: [String: Data] = [:]) {
        self.document = document
        self.topLevelExtras = topLevelExtras
        self.cueExtras = cueExtras
        self.sceneExtras = sceneExtras
    }
}

public enum ShowStore {
    public static let knownTopLevel: Set<String> = [
        "schemaVersion", "title", "eventDate", "venue", "doors", "start", "mediaRootHint",
        "settings", "cues", "scenes", "operatorDecisions"
    ]

    public static func load(data: Data) throws -> StoredShow {
        let readable = try repaired(data)
        let document = try JSONDecoder().decode(ShowDocument.self, from: readable)
        guard let root = try JSONSerialization.jsonObject(with: readable) as? [String: Any] else {
            throw ShowStoreError.unreadable
        }
        let extras = root.filter { !knownTopLevel.contains($0.key) }
        let extraData = try JSONSerialization.data(withJSONObject: extras, options: [.sortedKeys])
        var cueExtras: [String: Data] = [:]
        if let cues = root["cues"] as? [[String: Any]] {
            for cue in cues {
                guard let id = cue["id"] as? String else { continue }
                let leftover = cue.filter { !Self.knownCueKeys.contains($0.key) }
                if !leftover.isEmpty {
                    cueExtras[id] = try JSONSerialization.data(withJSONObject: leftover, options: [.sortedKeys])
                }
            }
        }
        var sceneExtras: [String: Data] = [:]
        if let scenes = root["scenes"] as? [[String: Any]] {
            for scene in scenes {
                guard let id = scene["id"] as? String else { continue }
                let leftover = scene.filter { !Self.knownSceneKeys.contains($0.key) }
                if !leftover.isEmpty {
                    sceneExtras[id] = try JSONSerialization.data(withJSONObject: leftover, options: [.sortedKeys])
                }
            }
        }
        return StoredShow(document: document, topLevelExtras: extraData, cueExtras: cueExtras, sceneExtras: sceneExtras)
    }

    public static func encode(_ stored: StoredShow) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let core = try encoder.encode(stored.document)
        guard var root = try JSONSerialization.jsonObject(with: core) as? [String: Any] else {
            throw ShowStoreError.unreadable
        }
        if let extras = try JSONSerialization.jsonObject(with: stored.topLevelExtras) as? [String: Any] {
            for (key, value) in extras where root[key] == nil {
                root[key] = value
            }
        }
        if var cues = root["cues"] as? [[String: Any]] {
            for index in cues.indices {
                guard let id = cues[index]["id"] as? String, let data = stored.cueExtras[id] else { continue }
                if let extra = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    for (key, value) in extra where cues[index][key] == nil {
                        cues[index][key] = value
                    }
                }
            }
            root["cues"] = cues
        }
        if var scenes = root["scenes"] as? [[String: Any]] {
            for index in scenes.indices {
                guard let id = scenes[index]["id"] as? String, let data = stored.sceneExtras[id] else { continue }
                if let extra = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    for (key, value) in extra where scenes[index][key] == nil {
                        scenes[index][key] = value
                    }
                }
            }
            root["scenes"] = scenes
        }
        let sanitized = sanitize(root)
        guard let object = sanitized as? [String: Any] else { throw ShowStoreError.unreadable }
        return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    }

    public static func saveAtomic(_ stored: StoredShow, to url: URL) throws {
        let data = try encode(stored)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            let backup = url.appendingPathExtension("bak")
            try? FileManager.default.removeItem(at: backup)
            try FileManager.default.copyItem(at: url, to: backup)
        }
        let temporary = url.appendingPathExtension("tmp-\(UUID().uuidString)")
        try data.write(to: temporary, options: [.atomic])
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: url)
        }
    }

    private static let knownCueKeys: Set<String> = [
        "id", "section", "title", "trigger", "stopHint", "enabled", "availability", "notes", "visual", "audio"
    ]
    private static let knownSceneKeys: Set<String> = [
        "id", "title", "description", "indicativeTime", "estimatedDurationSeconds", "durationNote",
        "artists", "narrators", "props", "entrance", "exit", "lightingNotes", "micNotes", "effectsNotes",
        "checklist", "startSignal", "endSignal", "cueIDs", "needsConfirmation", "confirmationNote", "sources"
    ]

    /// JSON numbers 0 and 1 bridge to Bool in Swift. Treating them as booleans
    /// rewrote durations and gains, and the show then refused to open.
    private static let numericKeys: Set<String> = [
        "transitionSeconds", "gain", "durationHintSeconds", "holdAtSeconds",
        "fadeSeconds", "masterGain", "estimatedDurationSeconds", "quantity", "schemaVersion"
    ]

    private static func repaired(_ data: Data) throws -> Data {
        let root = try JSONSerialization.jsonObject(with: data)
        let fixed = restoreNumbers(root)
        return try JSONSerialization.data(withJSONObject: fixed)
    }

    private static func restoreNumbers(_ value: Any) -> Any {
        if let dictionary = value as? [String: Any] {
            var copy: [String: Any] = [:]
            for (key, item) in dictionary {
                if numericKeys.contains(key), let number = item as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
                    copy[key] = number.boolValue ? 1.0 : 0.0
                } else {
                    copy[key] = restoreNumbers(item)
                }
            }
            return copy
        }
        if let array = value as? [Any] {
            return array.map { restoreNumbers($0) }
        }
        return value
    }

    private static func sanitize(_ value: Any) -> Any {
        if value is NSNull { return value }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue }
            let rounded = (number.doubleValue * 1000).rounded() / 1000
            return rounded
        }
        if let dictionary = value as? [String: Any] {
            return dictionary.mapValues { sanitize($0) }
        }
        if let array = value as? [Any] {
            return array.map { sanitize($0) }
        }
        return value
    }
}

public enum ShowStoreError: Error {
    case unreadable
}

public struct SessionSnapshot: Codable, Equatable, Sendable {
    public var selectedCueID: String?
    public var armedCueID: String?
    public var sceneIndex: Int
    public var checkedItemIDs: [String]
    public var masterGain: Double
    public var wasInterrupted: Bool

    public init(session: ShowSession, wasInterrupted: Bool) {
        selectedCueID = session.selectedCueID
        armedCueID = session.armedCueID
        sceneIndex = session.sceneIndex
        checkedItemIDs = session.checkedItemIDs.sorted()
        masterGain = session.masterGain
        self.wasInterrupted = wasInterrupted
    }
}
