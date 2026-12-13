import Foundation

public enum SessionPhase: String, Codable, Equatable, Sendable {
    case editing, preflight, ready, live, ended, fault, suspended
}

public enum VisualProgram: Equatable, Sendable {
    case black
    case loading(cueID: String)
    case playing(cueID: String)
    case paused(cueID: String)
    case held(cueID: String)
    case error(cueID: String, message: String)
}

public enum ChannelProgram: Equatable, Sendable {
    case idle
    case playing(cueID: String)
    case fading(cueID: String)
}

public enum CueMark: String, Codable, Equatable, Sendable {
    case completed, skipped, excluded, error
}

public struct CueCommit: Equatable, Sendable {
    public var token: UUID
    public var cueID: String
    public var visualBefore: VisualProgram
    public var musicBefore: ChannelProgram
    public var effectBefore: ChannelProgram
}

public enum MasterGain {
    public static let unity = 1.0
    public static let maximum = 1.5
}

public struct ShowSession: Equatable, Sendable {
    public var phase: SessionPhase
    public var selectedCueID: String?
    public var armedCueID: String?
    public var lastExecutedCueID: String?
    public var visual: VisualProgram
    public var music: ChannelProgram
    public var effect: ChannelProgram
    public var videoSilenced: Bool
    public var videoPaused: Bool
    public var commit: CueCommit?
    public var playbackToken: UUID?
    public var statusMessage: String?
    public var marks: [String: CueMark]
    public var sceneIndex: Int
    public var checkedItemIDs: Set<String>
    public var masterGain: Double
    public var muted: Bool
    public var outputArmed: Bool
    public var rehearsalWithoutOutput: Bool
    public var testPatternOn: Bool
    public var audioTestOn: Bool

    public init(
        phase: SessionPhase = .editing,
        selectedCueID: String? = nil,
        armedCueID: String? = nil,
        lastExecutedCueID: String? = nil,
        visual: VisualProgram = .black,
        music: ChannelProgram = .idle,
        effect: ChannelProgram = .idle,
        videoSilenced: Bool = false,
        videoPaused: Bool = false,
        commit: CueCommit? = nil,
        playbackToken: UUID? = nil,
        statusMessage: String? = nil,
        marks: [String: CueMark] = [:],
        sceneIndex: Int = 0,
        checkedItemIDs: Set<String> = [],
        masterGain: Double = 0.7,
        muted: Bool = false,
        outputArmed: Bool = false,
        rehearsalWithoutOutput: Bool = false,
        testPatternOn: Bool = false,
        audioTestOn: Bool = false
    ) {
        self.phase = phase
        self.selectedCueID = selectedCueID
        self.armedCueID = armedCueID
        self.lastExecutedCueID = lastExecutedCueID
        self.visual = visual
        self.music = music
        self.effect = effect
        self.videoSilenced = videoSilenced
        self.videoPaused = videoPaused
        self.commit = commit
        self.playbackToken = playbackToken
        self.statusMessage = statusMessage
        self.marks = marks
        self.sceneIndex = sceneIndex
        self.checkedItemIDs = checkedItemIDs
        self.masterGain = masterGain
        self.muted = muted
        self.outputArmed = outputArmed
        self.rehearsalWithoutOutput = rehearsalWithoutOutput
        self.testPatternOn = testPatternOn
        self.audioTestOn = audioTestOn
    }

    public var isCommitting: Bool { commit != nil }

    public static func opening(_ show: ShowDocument) -> ShowSession {
        ShowSession(
            selectedCueID: show.cues.first?.id,
            masterGain: show.settings.masterGain
        )
    }
}

public enum SessionCommand: Equatable, Sendable {
    case select(String)
    case armSelected
    case arm(String)
    case go
    case skipArmed
    case black
    case stopAll
    case stopAudio
    case togglePause
    case previousSlide
    case replay
    case commitSucceeded(UUID)
    case commitFailed(UUID, String)
    case mediaEnded(UUID, String)
    case fadeFinished(UUID)
    case advanceScene
    case retreatScene
    case toggleCheck(String)
    case exclude(String)
    case beginLive(rehearsal: Bool)
    case endShow
    case outputLost
    case outputRearmed
    case setPhase(SessionPhase)
    case setMasterGain(Double)
    case setMuted(Bool)
    case setTestPattern(Bool)
    case setAudioTest(Bool)
}

public enum EngineEffect: Equatable, Sendable {
    case perform(cueID: String, token: UUID)
    case emergencyBlack(token: UUID)
    case stopAll(token: UUID)
    case stopAudio(token: UUID)
    case pause(token: UUID)
    case resume(token: UUID)
}

public struct ReduceResult: Equatable, Sendable {
    public var session: ShowSession
    public var effects: [EngineEffect]

    public init(session: ShowSession, effects: [EngineEffect] = []) {
        self.session = session
        self.effects = effects
    }
}

public enum ShowReducer {
    public static func reduce(
        show: ShowDocument,
        session: ShowSession,
        command: SessionCommand,
        token: UUID = UUID()
    ) -> ReduceResult {
        var state = session
        switch command {
        case .select(let id):
            guard show.cue(id) != nil else { return ReduceResult(session: state) }
            state.selectedCueID = id
            return ReduceResult(session: state)

        case .armSelected:
            guard let id = state.selectedCueID else {
                state.statusMessage = "Nessun cue selezionato."
                return ReduceResult(session: state)
            }
            return reduce(show: show, session: state, command: .arm(id), token: token)

        case .arm(let id):
            guard let cue = show.cue(id) else {
                state.statusMessage = "Cue assente."
                return ReduceResult(session: state)
            }
            if Self.onAirCueID(state.visual) == id {
                return ReduceResult(session: state)
            }
            if cue.availability == .placeholder {
                state.statusMessage = "\(id) è un segnaposto senza media: non si può armare."
                return ReduceResult(session: state)
            }
            state.selectedCueID = id
            state.armedCueID = id
            state.statusMessage = "Armato \(id) · \(cue.title). Non è in onda."
            return ReduceResult(session: state)

        case .go:
            return go(show: show, state: &state, token: token)

        case .skipArmed:
            guard let id = state.armedCueID else {
                state.statusMessage = "Niente da saltare."
                return ReduceResult(session: state)
            }
            state.marks[id] = .skipped
            state.armedCueID = nextAutomatic(after: id, show: show, session: state)
            state.statusMessage = "Saltato \(id)."
            return ReduceResult(session: state)

        case .black:
            let stopToken = token
            state.commit = nil
            state.playbackToken = stopToken
            state.visual = .black
            state.videoPaused = false
            state.videoSilenced = false
            state.statusMessage = "Nero. L'audio indipendente resta."
            return ReduceResult(session: state, effects: [.emergencyBlack(token: stopToken)])

        case .stopAll:
            return stopEverything(state: &state, token: token, message: "Stop tutto. Nero e silenzio.")

        case .stopAudio:
            state.music = .idle
            state.effect = .idle
            state.videoSilenced = true
            state.statusMessage = "Audio fermo. L'immagine resta."
            return ReduceResult(session: state, effects: [.stopAudio(token: state.playbackToken ?? token)])

        case .togglePause:
            switch state.visual {
            case .playing(let id):
                state.visual = .paused(cueID: id)
                state.videoPaused = true
                state.statusMessage = "Pausa immagine."
                return ReduceResult(session: state, effects: [.pause(token: state.playbackToken ?? token)])
            case .paused(let id):
                state.visual = .playing(cueID: id)
                state.videoPaused = false
                state.statusMessage = "Immagine ripresa."
                return ReduceResult(session: state, effects: [.resume(token: state.playbackToken ?? token)])
            default:
                state.statusMessage = "Nessun video da mettere in pausa."
                return ReduceResult(session: state)
            }

        case .previousSlide:
            let current = Self.onAirCueID(state.visual) ?? state.lastExecutedCueID
            guard let current, let index = show.cues.firstIndex(where: { $0.id == current }) else {
                state.statusMessage = "Non c'è una slide prima."
                return ReduceResult(session: state)
            }
            guard let previous = show.cues[..<index].last(where: { cue in
                cue.enabled && cue.availability != .placeholder && (cue.visual.action == .image || cue.visual.action == .video)
            }) else {
                state.statusMessage = "Non c'è una slide prima."
                return ReduceResult(session: state)
            }
            state.selectedCueID = previous.id
            state.armedCueID = previous.id
            return go(show: show, state: &state, token: token)

        case .replay:
            guard let id = state.lastExecutedCueID, show.cue(id) != nil else {
                state.statusMessage = "Nessun cue da ripetere."
                return ReduceResult(session: state)
            }
            guard state.commit == nil else { return ReduceResult(session: state) }
            guard let cue = show.cue(id), cue.availability != .placeholder else {
                state.statusMessage = "Questo cue non si può ripetere."
                return ReduceResult(session: state)
            }
            let before = state
            state.commit = CueCommit(
                token: token,
                cueID: id,
                visualBefore: before.visual,
                musicBefore: before.music,
                effectBefore: before.effect
            )
            state.visual = .loading(cueID: id)
            state.statusMessage = "Ripeto \(id)."
            return ReduceResult(session: state, effects: [.perform(cueID: id, token: token)])

        case .commitSucceeded(let succeeded):
            guard let commit = state.commit, commit.token == succeeded, let cue = show.cue(commit.cueID) else {
                return ReduceResult(session: state)
            }
            apply(cue: cue, state: &state)
            state.playbackToken = succeeded
            state.lastExecutedCueID = cue.id
            state.marks[cue.id] = .completed
            if state.armedCueID == cue.id {
                state.armedCueID = nextAutomatic(after: cue.id, show: show, session: state)
            }
            state.commit = nil
            if state.phase == .ready { state.phase = .live }
            state.statusMessage = "In onda \(cue.id)."
            return ReduceResult(session: state)

        case .commitFailed(let failed, let message):
            guard let commit = state.commit, commit.token == failed else {
                return ReduceResult(session: state)
            }
            state.visual = commit.visualBefore
            state.music = commit.musicBefore
            state.effect = commit.effectBefore
            state.marks[commit.cueID] = .error
            state.statusMessage = message
            state.commit = nil
            return ReduceResult(session: state)

        case .mediaEnded(let endedToken, let cueID):
            guard state.playbackToken == endedToken else { return ReduceResult(session: state) }
            guard let cue = show.cue(cueID) else { return ReduceResult(session: state) }
            switch state.visual {
            case .playing(let id), .paused(let id):
                guard id == cueID else { return ReduceResult(session: state) }
            default:
                return ReduceResult(session: state)
            }
            switch cue.visual.endPolicy {
            case .black:
                state.visual = .black
                state.videoPaused = false
                return ReduceResult(session: state)
            case .hold:
                state.visual = .held(cueID: cueID)
                state.videoPaused = true
                return ReduceResult(session: state)
            case .loop, .manual:
                return ReduceResult(session: state)
            case .follow:
                guard let next = nextAutomatic(after: cueID, show: show, session: state), next != cueID else {
                    state.visual = .black
                    return ReduceResult(session: state)
                }
                state.armedCueID = next
                state.visual = .black
                return go(show: show, state: &state, token: token)
            }

        case .fadeFinished(let fadeToken):
            guard state.playbackToken == fadeToken || state.commit?.token == fadeToken else {
                return ReduceResult(session: state)
            }
            if case .fading = state.music { state.music = .idle }
            if case .fading = state.effect { state.effect = .idle }
            return ReduceResult(session: state)

        case .advanceScene:
            guard state.sceneIndex + 1 < show.scenes.count else { return ReduceResult(session: state) }
            state.sceneIndex += 1
            let scene = show.scenes[state.sceneIndex]
            state.statusMessage = "Scena \(scene.id) · \(scene.title). Audio e video invariati."
            return ReduceResult(session: state)

        case .retreatScene:
            guard state.sceneIndex > 0 else { return ReduceResult(session: state) }
            state.sceneIndex -= 1
            let scene = show.scenes[state.sceneIndex]
            state.statusMessage = "Scena \(scene.id) · \(scene.title). Audio e video invariati."
            return ReduceResult(session: state)

        case .toggleCheck(let itemID):
            if state.checkedItemIDs.contains(itemID) {
                state.checkedItemIDs.remove(itemID)
            } else {
                state.checkedItemIDs.insert(itemID)
            }
            return ReduceResult(session: state)

        case .exclude(let id):
            state.marks[id] = .excluded
            if state.armedCueID == id {
                state.armedCueID = nextAutomatic(after: id, show: show, session: state)
            }
            state.statusMessage = "\(id) escluso dalla sequenza."
            return ReduceResult(session: state)

        case .beginLive(let rehearsal):
            var stopped = stopEverything(state: &state, token: token, message: nil)
            stopped.session.phase = .live
            stopped.session.rehearsalWithoutOutput = rehearsal
            stopped.session.outputArmed = !rehearsal
            stopped.session.armedCueID = firstAutomatic(show: show, session: stopped.session)
            stopped.session.selectedCueID = stopped.session.armedCueID ?? stopped.session.selectedCueID
            stopped.session.sceneIndex = 0
            stopped.session.testPatternOn = false
            stopped.session.audioTestOn = false
            stopped.session.statusMessage = rehearsal
                ? "Prova senza proiettore. Schermo nero, niente in onda."
                : "Spettacolo. Schermo nero, niente in onda."
            return stopped

        case .endShow:
            var stopped = stopEverything(state: &state, token: token, message: "Spettacolo chiuso.")
            stopped.session.phase = .ended
            stopped.session.outputArmed = false
            return stopped

        case .outputLost:
            var stopped = stopEverything(state: &state, token: token, message: "Uscita persa. Nero e silenzio. Serve un riarmo.")
            stopped.session.phase = .suspended
            stopped.session.outputArmed = false
            return stopped

        case .outputRearmed:
            guard state.phase == .suspended || state.phase == .fault || state.phase == .live else {
                return ReduceResult(session: state)
            }
            state.phase = .live
            state.outputArmed = true
            state.rehearsalWithoutOutput = false
            state.visual = .black
            state.statusMessage = "Uscita riarmata. Lo schermo resta nero finché non premi GO."
            return ReduceResult(session: state)

        case .setPhase(let phase):
            state.phase = phase
            return ReduceResult(session: state)

        case .setMasterGain(let gain):
            state.masterGain = min(MasterGain.maximum, max(0, gain))
            return ReduceResult(session: state)

        case .setMuted(let muted):
            state.muted = muted
            return ReduceResult(session: state)

        case .setTestPattern(let on):
            state.testPatternOn = on
            return ReduceResult(session: state)

        case .setAudioTest(let on):
            state.audioTestOn = on
            return ReduceResult(session: state)
        }
    }

    public static func automatic(_ cue: Cue, session: ShowSession) -> Bool {
        if session.marks[cue.id] == .excluded || session.marks[cue.id] == .skipped { return false }
        if !cue.enabled { return false }
        if cue.availability == .placeholder { return false }
        return true
    }

    public static func firstAutomatic(show: ShowDocument, session: ShowSession) -> String? {
        show.cues.first { automatic($0, session: session) }?.id
    }

    public static func nextAutomatic(after id: String, show: ShowDocument, session: ShowSession) -> String? {
        guard let index = show.cues.firstIndex(where: { $0.id == id }) else { return nil }
        return show.cues.dropFirst(index + 1).first { automatic($0, session: session) }?.id
    }

    private static func onAirCueID(_ visual: VisualProgram) -> String? {
        switch visual {
        case .loading(let id), .playing(let id), .paused(let id), .held(let id):
            return id
        case .black, .error:
            return nil
        }
    }

    private static func go(show: ShowDocument, state: inout ShowSession, token: UUID) -> ReduceResult {
        guard state.phase == .ready || state.phase == .live else {
            state.statusMessage = (state.phase == .suspended || state.phase == .fault)
                ? "Prima conferma uscita e audio. GO è fermo."
                : "GO è attivo in spettacolo."
            return ReduceResult(session: state)
        }
        if state.testPatternOn || state.audioTestOn {
            state.statusMessage = "Ferma il test prima di GO."
            return ReduceResult(session: state)
        }
        if state.commit != nil { return ReduceResult(session: state) }
        guard let id = state.armedCueID, let cue = show.cue(id) else {
            state.statusMessage = "Nessun cue armato."
            return ReduceResult(session: state)
        }
        if state.marks[id] == .excluded {
            state.statusMessage = "\(id) è escluso."
            return ReduceResult(session: state)
        }
        if cue.availability == .placeholder {
            state.statusMessage = "\(id) non ha un media. Non parte."
            return ReduceResult(session: state)
        }
        let beforeVisual = state.visual
        let beforeMusic = state.music
        let beforeEffect = state.effect
        state.commit = CueCommit(
            token: token,
            cueID: id,
            visualBefore: beforeVisual,
            musicBefore: beforeMusic,
            effectBefore: beforeEffect
        )
        state.visual = .loading(cueID: id)
        state.statusMessage = "Preparo \(id)…"
        return ReduceResult(session: state, effects: [.perform(cueID: id, token: token)])
    }

    private static func stopEverything(state: inout ShowSession, token: UUID, message: String?) -> ReduceResult {
        state.commit = nil
        state.playbackToken = token
        state.visual = .black
        state.music = .idle
        state.effect = .idle
        state.videoPaused = false
        state.videoSilenced = false
        state.testPatternOn = false
        state.audioTestOn = false
        if let message { state.statusMessage = message }
        return ReduceResult(session: state, effects: [.stopAll(token: token)])
    }

    private static func apply(cue: Cue, state: inout ShowSession) {
        switch cue.visual.action {
        case .keep:
            if case .loading = state.visual {
                state.visual = state.commit?.visualBefore ?? .black
            }
        case .black:
            state.visual = .black
            state.videoPaused = false
            state.videoSilenced = false
        case .image, .video:
            state.visual = .playing(cueID: cue.id)
            state.videoPaused = false
            state.videoSilenced = false
        }
        for action in cue.audio {
            switch action.action {
            case .keep:
                break
            case .play:
                switch action.channel {
                case .music: state.music = .playing(cueID: cue.id)
                case .effect: state.effect = .playing(cueID: cue.id)
                }
            case .stop:
                switch action.channel {
                case .music: state.music = .idle
                case .effect: state.effect = .idle
                }
            case .fadeOut:
                switch action.channel {
                case .music: state.music = .fading(cueID: cue.id)
                case .effect: state.effect = .fading(cueID: cue.id)
                }
            }
        }
        if !cue.audio.contains(where: { $0.channel == .music }) {
            state.music = .idle
        }
    }
}
