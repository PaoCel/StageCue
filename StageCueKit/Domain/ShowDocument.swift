import Foundation

public enum VisualKind: String, Codable, Equatable, Sendable {
    case keep, black, image, video
}

public enum EndPolicy: String, Codable, Equatable, Sendable {
    case manual, black, hold, loop, follow
}

public enum AudioChannel: String, Codable, Equatable, Sendable {
    case music, effect
}

public enum AudioKind: String, Codable, Equatable, Sendable {
    case play, stop, fadeOut, keep
}

public enum CueAvailability: String, Codable, Equatable, Sendable {
    case normal, proposal, optional, reserve, placeholder
}

public enum DecisionStatus: String, Codable, Equatable, Sendable {
    case unconfirmed, confirmed, rejected
}

public enum PropPhase: String, Codable, Equatable, Sendable {
    case prepare, place, strike
}

public struct VisualAction: Codable, Equatable, Sendable {
    public var action: VisualKind
    public var endPolicy: EndPolicy
    public var gain: Double
    public var transitionSeconds: Double
    public var file: String?
    public var backupFile: String?
    public var durationHintSeconds: Double?
    public var holdAtSeconds: Double?

    public init(
        action: VisualKind,
        endPolicy: EndPolicy,
        gain: Double,
        transitionSeconds: Double,
        file: String? = nil,
        backupFile: String? = nil,
        durationHintSeconds: Double? = nil,
        holdAtSeconds: Double? = nil
    ) {
        self.action = action
        self.endPolicy = endPolicy
        self.gain = gain
        self.transitionSeconds = transitionSeconds
        self.file = file
        self.backupFile = backupFile
        self.durationHintSeconds = durationHintSeconds
        self.holdAtSeconds = holdAtSeconds
    }
}

public struct AudioAction: Codable, Equatable, Sendable {
    public var channel: AudioChannel
    public var action: AudioKind
    public var file: String?
    public var gain: Double?
    public var durationHintSeconds: Double?
    public var loop: Bool?
    public var fadeSeconds: Double

    public init(
        channel: AudioChannel,
        action: AudioKind,
        file: String? = nil,
        gain: Double? = nil,
        durationHintSeconds: Double? = nil,
        loop: Bool? = nil,
        fadeSeconds: Double
    ) {
        self.channel = channel
        self.action = action
        self.file = file
        self.gain = gain
        self.durationHintSeconds = durationHintSeconds
        self.loop = loop
        self.fadeSeconds = fadeSeconds
    }
}

public struct Cue: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var section: String
    public var title: String
    public var trigger: String
    public var stopHint: String
    public var enabled: Bool
    public var availability: CueAvailability
    public var notes: String
    public var visual: VisualAction
    public var audio: [AudioAction]

    public init(
        id: String,
        section: String,
        title: String,
        trigger: String,
        stopHint: String = "",
        enabled: Bool,
        availability: CueAvailability,
        notes: String = "",
        visual: VisualAction,
        audio: [AudioAction] = []
    ) {
        self.id = id
        self.section = section
        self.title = title
        self.trigger = trigger
        self.stopHint = stopHint
        self.enabled = enabled
        self.availability = availability
        self.notes = notes
        self.visual = visual
        self.audio = audio
    }
}

public struct PropItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var phase: PropPhase
    public var notes: String
    public var needsConfirmation: Bool
    /// Compilato solo se il copione indica una quantità. Inventario di dettaglio: P1.
    public var quantity: Int?
    /// Dove sta l'oggetto, solo se il copione lo dice.
    public var storageLocation: String?
    /// Chi lo gestisce, solo se il copione lo nomina. Assegnazione responsabilità: P1.
    public var assignee: String?

    public init(
        id: String,
        name: String,
        phase: PropPhase,
        notes: String = "",
        needsConfirmation: Bool = false,
        quantity: Int? = nil,
        storageLocation: String? = nil,
        assignee: String? = nil
    ) {
        self.id = id
        self.name = name
        self.phase = phase
        self.notes = notes
        self.needsConfirmation = needsConfirmation
        self.quantity = quantity
        self.storageLocation = storageLocation
        self.assignee = assignee
    }
}

public struct ChecklistItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var needsConfirmation: Bool
    public var assignee: String?

    public init(id: String, text: String, needsConfirmation: Bool = false, assignee: String? = nil) {
        self.id = id
        self.text = text
        self.needsConfirmation = needsConfirmation
        self.assignee = assignee
    }
}

public struct Scene: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var sceneDescription: String
    public var indicativeTime: String?
    public var estimatedDurationSeconds: Int?
    public var durationNote: String
    public var artists: [String]
    public var narrators: [String]
    public var props: [PropItem]
    public var entrance: String
    public var exit: String
    public var lightingNotes: String
    public var micNotes: String
    public var effectsNotes: String
    public var checklist: [ChecklistItem]
    public var startSignal: String
    public var endSignal: String
    public var cueIDs: [String]
    public var needsConfirmation: Bool
    public var confirmationNote: String
    public var sources: [String]

    public enum CodingKeys: String, CodingKey {
        case id, title, indicativeTime, estimatedDurationSeconds, durationNote
        case artists, narrators, props, entrance, exit, lightingNotes, micNotes, effectsNotes
        case checklist, startSignal, endSignal, cueIDs, needsConfirmation, confirmationNote, sources
        case sceneDescription = "description"
    }

    public init(
        id: String,
        title: String,
        sceneDescription: String,
        indicativeTime: String? = nil,
        estimatedDurationSeconds: Int? = nil,
        durationNote: String = "",
        artists: [String] = [],
        narrators: [String] = [],
        props: [PropItem] = [],
        entrance: String = "",
        exit: String = "",
        lightingNotes: String = "",
        micNotes: String = "",
        effectsNotes: String = "",
        checklist: [ChecklistItem] = [],
        startSignal: String = "",
        endSignal: String = "",
        cueIDs: [String] = [],
        needsConfirmation: Bool = false,
        confirmationNote: String = "",
        sources: [String] = []
    ) {
        self.id = id
        self.title = title
        self.sceneDescription = sceneDescription
        self.indicativeTime = indicativeTime
        self.estimatedDurationSeconds = estimatedDurationSeconds
        self.durationNote = durationNote
        self.artists = artists
        self.narrators = narrators
        self.props = props
        self.entrance = entrance
        self.exit = exit
        self.lightingNotes = lightingNotes
        self.micNotes = micNotes
        self.effectsNotes = effectsNotes
        self.checklist = checklist
        self.startSignal = startSignal
        self.endSignal = endSignal
        self.cueIDs = cueIDs
        self.needsConfirmation = needsConfirmation
        self.confirmationNote = confirmationNote
        self.sources = sources
    }
}

public struct ShowSettings: Codable, Equatable, Sendable {
    public var masterGain: Double
    public var outputAspectRatio: String
    public var startBlack: Bool
    public var audioRoute: String

    public init(masterGain: Double, outputAspectRatio: String, startBlack: Bool, audioRoute: String) {
        self.masterGain = masterGain
        self.outputAspectRatio = outputAspectRatio
        self.startBlack = startBlack
        self.audioRoute = audioRoute
    }
}

public struct OperatorDecision: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var status: DecisionStatus

    public enum CodingKeys: String, CodingKey {
        case id, status
        case text = "description"
    }

    public init(id: String, text: String, status: DecisionStatus) {
        self.id = id
        self.text = text
        self.status = status
    }
}

public struct ShowDocument: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var title: String
    public var eventDate: String?
    public var venue: String?
    public var doors: String?
    public var start: String?
    public var mediaRootHint: String
    public var settings: ShowSettings
    public var cues: [Cue]
    public var scenes: [Scene]
    public var operatorDecisions: [OperatorDecision]
    /// Schema più nuovo di quello che questa build sa scrivere in modo completo.
    public var openedNewerSchema: Bool = false

    public enum CodingKeys: String, CodingKey {
        case schemaVersion, title, eventDate, venue, doors, start, mediaRootHint
        case settings, cues, scenes, operatorDecisions
    }

    public init(
        schemaVersion: Int = ShowDocument.currentSchemaVersion,
        title: String,
        eventDate: String? = nil,
        venue: String? = nil,
        doors: String? = nil,
        start: String? = nil,
        mediaRootHint: String,
        settings: ShowSettings,
        cues: [Cue],
        scenes: [Scene] = [],
        operatorDecisions: [OperatorDecision] = []
    ) {
        self.schemaVersion = schemaVersion
        self.title = title
        self.eventDate = eventDate
        self.venue = venue
        self.doors = doors
        self.start = start
        self.mediaRootHint = mediaRootHint
        self.settings = settings
        self.cues = cues
        self.scenes = scenes
        self.operatorDecisions = operatorDecisions
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(eventDate, forKey: .eventDate)
        try container.encodeIfPresent(venue, forKey: .venue)
        try container.encodeIfPresent(doors, forKey: .doors)
        try container.encodeIfPresent(start, forKey: .start)
        try container.encode(mediaRootHint, forKey: .mediaRootHint)
        try container.encode(settings, forKey: .settings)
        try container.encode(cues, forKey: .cues)
        try container.encode(scenes, forKey: .scenes)
        try container.encode(operatorDecisions, forKey: .operatorDecisions)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawVersion = try container.decode(Int.self, forKey: .schemaVersion)
        title = try container.decode(String.self, forKey: .title)
        eventDate = try container.decodeIfPresent(String.self, forKey: .eventDate)
        venue = try container.decodeIfPresent(String.self, forKey: .venue)
        doors = try container.decodeIfPresent(String.self, forKey: .doors)
        start = try container.decodeIfPresent(String.self, forKey: .start)
        mediaRootHint = try container.decode(String.self, forKey: .mediaRootHint)
        settings = try container.decode(ShowSettings.self, forKey: .settings)
        cues = try container.decode([Cue].self, forKey: .cues)
        scenes = try container.decodeIfPresent([Scene].self, forKey: .scenes) ?? []
        operatorDecisions = try container.decodeIfPresent([OperatorDecision].self, forKey: .operatorDecisions) ?? []
        if rawVersion < 2 {
            schemaVersion = 2
            openedNewerSchema = false
        } else if rawVersion > ShowDocument.currentSchemaVersion {
            schemaVersion = rawVersion
            openedNewerSchema = true
        } else {
            schemaVersion = rawVersion
            openedNewerSchema = false
        }
    }

    public func cue(_ id: String) -> Cue? {
        cues.first { $0.id == id }
    }

    public func scene(_ id: String) -> Scene? {
        scenes.first { $0.id == id }
    }

    public static func empty(title: String) -> ShowDocument {
        ShowDocument(
            title: title,
            mediaRootHint: "Media",
            settings: ShowSettings(masterGain: 0.7, outputAspectRatio: "16:9", startBlack: true, audioRoute: "systemDefault"),
            cues: [
                Cue(
                    id: "C001",
                    section: "Apertura",
                    title: "Nero",
                    trigger: "Inizio.",
                    enabled: true,
                    availability: .normal,
                    visual: VisualAction(action: .black, endPolicy: .manual, gain: 0, transitionSeconds: 0)
                )
            ],
            scenes: [
                Scene(
                    id: "S001",
                    title: "Apertura",
                    sceneDescription: "Scena vuota di partenza. Aggiungi le indicazioni di palco.",
                    cueIDs: ["C001"]
                )
            ]
        )
    }
}
