import AppKit
import CoreAudio
import StageCueKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
@Observable
final class AppModel {
    var stored = StoredShow(document: .empty(title: "Nuovo spettacolo"))
    var session = ShowSession()
    var mediaRoot: URL?
    var showURL: URL?
    var desk: Desk = .home
    var stagePanelOpen = true
    var status = ""
    var displays: [DisplayInfo] = []
    var selectedDisplayID: UInt32?
    var audioOutputName = ""
    var findings: [MediaFinding] = []
    var scanNote = ""
    var currentTime = 0.0
    var currentDuration = 0.0
    var previewRevision = 0
    var previewLive = true
    var thumbnails: [String: NSImage] = [:]
    var previewMisses: Set<String> = []
    var recent: [String] = []
    var recovered = false
    private(set) var engine = PlaybackEngine()
    private var undoStack: [Data] = []
    private var keyMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var audioListener: AudioObjectPropertyListenerBlock?
    private let sleep = SleepAssertion()
    private let log = CueLog()
    var document: ShowDocument {
        get { stored.document }
        set { stored.document = newValue }
    }

    enum Desk { case home, show }

    /// Live edit sheet. Playback is left alone, including the opening loop.
    var parachuteOpen = false

    var route: Route {
        if desk == .home { return .home }
        switch session.phase {
        case .editing, .ended: return .editor
        case .preflight: return .preflight
        case .ready, .live, .fault, .suspended: return .live
        }
    }

    enum Route { case home, editor, preflight, live }

    var goLabel: String {
        guard let id = session.armedCueID, let cue = document.cue(id) else { return "GO — fine scaletta" }
        return "GO — \(id) \(cue.title)"
    }

    var currentScene: StageCueKit.Scene? {
        document.scenes.indices.contains(session.sceneIndex) ? document.scenes[session.sceneIndex] : nil
    }

    var nextScene: StageCueKit.Scene? {
        let index = session.sceneIndex + 1
        return document.scenes.indices.contains(index) ? document.scenes[index] : nil
    }

    init() {
        engine.onEvent = { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        engine.onVisualChange = { [weak self] in
            Task { @MainActor in self?.previewRevision += 1 }
        }
        engine.onTime = { [weak self] time, duration in
            Task { @MainActor in
                self?.currentTime = time
                self?.currentDuration = duration
            }
        }
        recent = UserDefaults.standard.stringArray(forKey: "stagecue.recent") ?? []
        audioOutputName = AudioRoute.outputName()
    }

    func start() {
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handleKey(event)
            }
        }
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.displaysChanged() }
            }
        }
        if audioListener == nil {
            audioListener = AudioRoute.observe { [weak self] name in
                Task { @MainActor in self?.audioChanged(name) }
            }
        }
        displays = ScreenRegistry.current()
        selectedDisplayID = displays.first { !$0.isMain && !$0.mirrored }?.id
        ensureBundledShow()
        if desk == .home {
            openBundled()
        }
    }

    func shutdown() {
        let interrupted = session.phase == .live || session.phase == .ready || session.phase == .fault || session.phase == .suspended
        saveSession(interrupted: interrupted)
        engine.apply(.stopAll(token: UUID()), show: document, root: mediaRoot)
        engine.closeOutput()
        sleep.end()
    }

    func dispatch(_ command: SessionCommand) {
        let before = session
        let result = ShowReducer.reduce(show: document, session: session, command: command)
        session = result.session
        if let message = session.statusMessage { status = message }
        for effect in result.effects {
            engine.apply(effect, show: document, root: mediaRoot)
        }
        if session.masterGain != before.masterGain || session.muted != before.muted {
            engine.setMaster(session.masterGain, muted: session.muted)
        }
        switch command {
        case .beginLive:
            sleep.begin()
            refreshThumbnail()
            log.write("live", cue: session.armedCueID, scene: currentScene?.id)
        case .endShow:
            sleep.end()
            engine.closeOutput()
            saveSession(interrupted: false)
            log.write("end", cue: nil, scene: nil)
        case .outputLost:
            engine.closeOutput()
            log.write("output-lost", cue: nil, scene: currentScene?.id)
        case .go, .advanceScene, .retreatScene, .black, .stopAll:
            saveSession(interrupted: session.phase == .live)
            log.write(String(describing: command), cue: session.armedCueID, scene: currentScene?.id)
        default:
            break
        }
        if case .commitSucceeded = command {
            refreshThumbnail()
        }
    }

    func handle(_ event: PlaybackEvent) {
        switch event {
        case .started(let token):
            dispatch(.commitSucceeded(token))
        case .failed(let token, let message):
            dispatch(.commitFailed(token, message))
        case .ended(let token, let cueID):
            dispatch(.mediaEnded(token, cueID))
        case .fadeFinished(let token):
            dispatch(.fadeFinished(token))
        }
    }

    func openBundled() {
        guard let url = Bundle.main.url(forResource: "VociDelNatale", withExtension: "json") else {
            status = "Il progetto di partenza non è nel bundle."
            return
        }
        let destination = supportDirectory().appending(path: "Shows/Voci del Natale/Show.json")
        if !FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.copyItem(at: url, to: destination)
        }
        openOntoDesk(url: destination)
    }

    func openOntoDesk(url: URL) {
        open(url: url)
        guard desk == .show, session.phase == .preflight else { return }
        startRehearsal()
    }

    func open(url: URL) {
        do {
            let data = try Data(contentsOf: url)
            stored = try ShowStore.load(data: data)
            showURL = url
            session = ShowSession.opening(document)
            engine.setMaster(session.masterGain, muted: false)
            desk = .show
            session.phase = .preflight
            recovered = false
            if let snapshot = readSnapshot(beside: url), snapshot.wasInterrupted {
                recovered = true
                session.selectedCueID = snapshot.selectedCueID
                session.armedCueID = snapshot.armedCueID
                session.sceneIndex = min(snapshot.sceneIndex, max(document.scenes.count - 1, 0))
                session.checkedItemIDs = Set(snapshot.checkedItemIDs)
                session.masterGain = snapshot.masterGain
                status = "Ripristino dopo un'interruzione: nero e silenzio. Scegli il punto, poi arma e GO."
            } else {
                status = "Progetto aperto. Nessun media in onda."
            }
            remember(url)
            resolveMediaRoot()
            if !recovered, let folder = mediaRoot?.lastPathComponent {
                status = "Progetto aperto. Cartella media: \(folder)."
            }
            refreshMediaList()
            refreshThumbnail()
        } catch {
            status = "Il progetto non si legge."
        }
    }

    func newShow() {
        stored = StoredShow(document: .empty(title: "Nuovo spettacolo"))
        let url = supportDirectory().appending(path: "Shows/Nuovo-\(Int(Date().timeIntervalSince1970))/Show.json")
        showURL = url
        session = ShowSession.opening(document)
        desk = .show
        session.phase = .editing
        mediaRoot = url.deletingLastPathComponent().appending(path: "Media")
        try? FileManager.default.createDirectory(at: mediaRoot!, withIntermediateDirectories: true)
        saveShow()
        status = "Nuovo spettacolo. Aggiungi cue e scene."
    }

    func saveShow() {
        guard let showURL else { return }
        if document.openedNewerSchema {
            status = "Questo file è di una versione più nuova: non lo sovrascrivo."
            return
        }
        do {
            try ShowStore.saveAtomic(stored, to: showURL)
            status = "Salvato nello spettacolo."
        } catch {
            status = "Salvataggio non riuscito."
        }
    }

    func undo() {
        guard let data = undoStack.popLast(), let loaded = try? ShowStore.load(data: data) else { return }
        stored = loaded
        saveShow()
        status = "Annullato."
    }

    func edit(_ body: (inout ShowDocument) -> Void) {
        let duringShow = session.phase == .live || session.phase == .ready || session.phase == .fault || session.phase == .suspended
        if duringShow && !parachuteOpen {
            status = "In spettacolo la scaletta è bloccata."
            return
        }
        if let data = try? ShowStore.encode(stored) {
            undoStack.append(data)
            if undoStack.count > 30 { undoStack.removeFirst() }
        }
        body(&document)
        saveShow()
    }

    /// Adds a blank slide after the one she is editing. Does not touch playback.
    func insertPassage(after id: String) -> String? {
        var created: String?
        edit { show in
            let newID = self.freshCueID(in: show)
            let section = show.cue(id)?.section ?? "In serata"
            let cue = Cue(
                id: newID,
                section: section,
                title: "Nuova slide",
                trigger: "Quando serve.",
                enabled: true,
                availability: .normal,
                visual: VisualAction(action: .black, endPolicy: .manual, gain: 0, transitionSeconds: 0)
            )
            if let index = show.cues.firstIndex(where: { $0.id == id }) {
                show.cues.insert(cue, at: index + 1)
            } else {
                show.cues.append(cue)
            }
            if let sceneIndex = show.scenes.firstIndex(where: { $0.cueIDs.contains(id) }) {
                var scene = show.scenes[sceneIndex]
                if let at = scene.cueIDs.firstIndex(of: id) {
                    scene.cueIDs.insert(newID, at: at + 1)
                } else {
                    scene.cueIDs.append(newID)
                }
                show.scenes[sceneIndex] = scene
            }
            created = newID
        }
        return created
    }

    /// Removes a slide that is not on air. The picture and sound already playing stay.
    func removePassage(_ id: String) -> Bool {
        if onAirCueID == id {
            status = "Questa è in onda: non la tolgo."
            return false
        }
        edit { show in
            show.cues.removeAll { $0.id == id }
            for index in show.scenes.indices {
                show.scenes[index].cueIDs.removeAll { $0 == id }
            }
        }
        return true
    }

    private var onAirCueID: String? {
        switch session.visual {
        case .playing(let id), .paused(let id), .held(let id), .loading(let id):
            return id
        case .black, .error:
            return nil
        }
    }

    func chooseMediaRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Collega"
        panel.message = "Scegli la cartella dei media, senza rinominare i file."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        mediaRoot = url
        UserDefaults.standard.set(url.path, forKey: rootKey)
        refreshMediaList()
        status = "Cartella collegata. I file originali restano dov'erano."
    }

    func refreshMediaList() {
        findings = MediaInspector.findings(show: document, root: mediaRoot)
        let missing = findings.filter { !$0.ok }.count
        scanNote = findings.isEmpty ? "Nessun file da verificare." : "\(findings.count - missing) pronti, \(missing) da vedere."
    }

    func preflightIssues() -> [PreflightIssue] {
        var issues = ShowValidator.validate(document)
        if mediaRoot == nil {
            issues.append(PreflightIssue(id: "root", severity: .blocking, message: "Collega la cartella media."))
        }
        let excluded = Set(session.marks.filter { $0.value == .excluded }.map(\.key))
        issues.append(contentsOf: MediaInspector.issues(show: document, findings: findings, excluded: excluded))
        if displays.contains(where: \.mirrored) {
            issues.append(PreflightIssue(id: "mirror", severity: .blocking, message: "Schermi in duplicazione. Passa a Estendi."))
        }
        if session.testPatternOn || session.audioTestOn {
            issues.append(PreflightIssue(id: "test", severity: .blocking, message: "Ferma il test di schermo o di audio prima di andare in spettacolo."))
        }
        return issues
    }

    func startOnProjector() {
        let blocking = preflightIssues().filter { $0.severity == .blocking }
        guard blocking.isEmpty else {
            status = blocking[0].message
            return
        }
        guard let id = selectedDisplayID else {
            status = "Scegli il proiettore."
            return
        }
        do {
            engine.stopAudioTest()
            engine.hideTestPattern()
            try engine.audience.arm(displayID: id)
            dispatch(.beginLive(rehearsal: false))
        } catch let error as OutputArmError {
            status = error.operatorMessage
        } catch {
            status = "L'uscita non si apre."
        }
    }

    func startRehearsal() {
        let blocking = preflightIssues().filter { $0.severity == .blocking && $0.id != "mirror" }
        guard blocking.isEmpty else {
            status = blocking[0].message
            return
        }
        engine.stopAudioTest()
        engine.hideTestPattern()
        dispatch(.beginLive(rehearsal: true))
        engine.audience.openPicture()
        NSApp.windows.first { $0.title != "Pubblico" && $0.isVisible }?.orderFront(nil)
    }

    func confirmAudioReady() {
        guard session.phase == .fault else { return }
        dispatch(.setPhase(.live))
        status = "Audio confermato. Niente riparte da solo: premi GO quando serve."
    }

    func rearmOutput() {
        guard let id = selectedDisplayID else { return }
        do {
            try engine.audience.arm(displayID: id)
            dispatch(.outputRearmed)
        } catch let error as OutputArmError {
            status = error.operatorMessage
        } catch {
            status = "Riarmo non riuscito."
        }
    }

    func runTestPattern() {
        guard let id = selectedDisplayID else {
            status = "Scegli il proiettore."
            return
        }
        let alert = NSAlert()
        alert.messageText = "Il pubblico non è in sala?"
        alert.informativeText = "Il test occupa solo il proiettore scelto. Fermalo prima dello spettacolo."
        alert.addButton(withTitle: "Mostra il test")
        alert.addButton(withTitle: "Annulla")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try engine.showTestPattern(displayID: id)
            dispatch(.setTestPattern(true))
            status = "Test immagine sul proiettore."
        } catch let error as OutputArmError {
            status = error.operatorMessage
        } catch {
            status = "Test non avviato."
        }
    }

    func stopTestPattern() {
        engine.hideTestPattern()
        dispatch(.setTestPattern(false))
    }

    func runAudioTest() {
        engine.startAudioTest()
        dispatch(.setAudioTest(true))
        status = "Tono breve, volume basso, sull'uscita di sistema: \(audioOutputName)."
    }

    func stopAudioTest() {
        engine.stopAudioTest()
        dispatch(.setAudioTest(false))
    }

    func exclude(_ id: String) {
        dispatch(.exclude(id))
        refreshMediaList()
    }

    func importFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.movie, .image, .audio, .mpeg4Movie, .png, .jpeg, .mp3]
        guard panel.runModal() == .OK else { return }
        edit { show in
            for url in panel.urls {
                guard let relative = self.storeImported(url) else { continue }
                let kind: VisualKind
                let ext = url.pathExtension.lowercased()
                if ["png", "jpg", "jpeg", "heic", "tif", "tiff"].contains(ext) {
                    kind = .image
                } else if ["mp3", "wav", "m4a", "aiff", "aif"].contains(ext) {
                    kind = .keep
                } else {
                    kind = .video
                }
                let id = self.freshCueID(in: show)
                var cue = Cue(
                    id: id,
                    section: "Importati",
                    title: url.deletingPathExtension().lastPathComponent,
                    trigger: "Manuale.",
                    enabled: true,
                    availability: .normal,
                    visual: VisualAction(
                        action: kind == .keep ? .black : kind,
                        endPolicy: kind == .image ? .manual : (kind == .video ? .black : .manual),
                        gain: kind == .video ? 1 : 0,
                        transitionSeconds: 0,
                        file: kind == .keep ? nil : relative
                    )
                )
                if kind == .keep {
                    cue.visual = VisualAction(action: .black, endPolicy: .manual, gain: 0, transitionSeconds: 0)
                    cue.audio = [AudioAction(channel: .music, action: .play, file: relative, gain: 1, loop: false, fadeSeconds: 0)]
                }
                show.cues.append(cue)
            }
        }
        refreshMediaList()
    }

    func refreshThumbnail() {
        guard let id = session.armedCueID else { return }
        guard thumbnails[id] == nil else { return }
        loadPreview(for: id)
    }

    /// Picture for Adesso’s next frame and for the editor. Does not start playback.
    func loadPreview(for id: String) {
        guard let cue = document.cue(id) else { return }
        guard cue.visual.action == .image || cue.visual.action == .video else { return }
        guard let file = cue.visual.file,
              let root = mediaRoot,
              case .success(let url) = PathResolver.resolve(relative: file, root: root) else {
            previewMisses.insert(id)
            previewRevision += 1
            return
        }
        previewMisses.remove(id)
        let action = cue.visual.action
        Task { [weak self] in
            let image: NSImage?
            if action == .image {
                image = NSImage(contentsOf: url)
            } else {
                image = await self?.engine.thumbnail(for: url, at: 1)
            }
            await MainActor.run {
                guard let self, self.document.cue(id)?.visual.file == file else { return }
                if let image {
                    self.thumbnails[id] = image
                    self.previewMisses.remove(id)
                } else {
                    self.previewMisses.insert(id)
                }
                self.previewRevision += 1
            }
        }
    }

    /// Keeps a chosen file inside the show folder and returns the name the show stores.
    /// Nothing on screen should show that name.
    func adoptMedia(from url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = url.standardizedFileURL
        guard FileManager.default.isReadableFile(atPath: file.path) else { return nil }
        if let root = mediaRoot?.standardizedFileURL {
            let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
            if file.path.hasPrefix(prefix) {
                let relative = String(file.path.dropFirst(prefix.count))
                if !relative.isEmpty, !relative.hasPrefix("/"), !relative.contains("..") {
                    return relative
                }
            }
        }
        let base = (mediaRoot ?? showURL?.deletingLastPathComponent().appending(path: "Media") ?? supportDirectory().appending(path: "Media")).standardizedFileURL
        let folder = base.appending(path: "StageCue", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stem = file.deletingPathExtension().lastPathComponent
            let ext = file.pathExtension
            var destination = folder.appending(path: file.lastPathComponent)
            if FileManager.default.fileExists(atPath: destination.path), destination.path != file.path {
                destination = folder.appending(path: "\(stem)-\(String(UUID().uuidString.prefix(4))).\(ext)")
            }
            if file.path != destination.path {
                try FileManager.default.copyItem(at: file, to: destination)
            }
            if mediaRoot == nil {
                mediaRoot = base
                UserDefaults.standard.set(base.path, forKey: rootKey)
            }
            let root = (mediaRoot ?? base).standardizedFileURL
            let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
            let relative = String(destination.standardizedFileURL.path.dropFirst(prefix.count))
            guard !relative.isEmpty, !relative.contains(".."), !relative.hasPrefix("/") else { return nil }
            return relative
        } catch {
            return nil
        }
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        let live = session.phase == .live || session.phase == .ready || session.phase == .fault || session.phase == .suspended
        guard live else { return event }
        if NSApp.keyWindow?.firstResponder is NSTextView { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) { return event }
        if event.keyCode == 124 && flags.contains(.option) {
            if !event.isARepeat { dispatch(.advanceScene) }
            return nil
        }
        if event.keyCode == 123 && flags.contains(.option) {
            if !event.isARepeat { dispatch(.retreatScene) }
            return nil
        }
        if flags.contains(.option) { return event }
        let liveKey = event.keyCode == 49 || event.keyCode == 124 || event.keyCode == 123 || event.keyCode == 126 || event.keyCode == 125 || event.keyCode == 36 || event.keyCode == 53
            || event.charactersIgnoringModifiers?.lowercased() == "n"
            || event.charactersIgnoringModifiers?.lowercased() == "s"
        if event.isARepeat { return liveKey ? nil : event }
        switch event.keyCode {
        case 49, 124: dispatch(.go); return nil
        case 126: nudgeSelection(-1); return nil
        case 125: nudgeSelection(1); return nil
        case 36: dispatch(.armSelected); return nil
        case 53: dispatch(.stopAll); return nil
        default:
            let characters = event.charactersIgnoringModifiers?.lowercased()
            if characters == "n" { dispatch(.black); return nil }
            if characters == "s" { dispatch(.stopAudio); return nil }
            return event
        }
    }

    private func nudgeSelection(_ delta: Int) {
        let ids = document.cues.map(\.id)
        guard !ids.isEmpty else { return }
        let current = session.selectedCueID.flatMap { ids.firstIndex(of: $0) } ?? 0
        let next = min(max(current + delta, 0), ids.count - 1)
        dispatch(.select(ids[next]))
    }

    private func displaysChanged() {
        displays = ScreenRegistry.current()
        let selectionExists = selectedDisplayID.map { id in
            displays.contains { $0.id == id && !$0.mirrored }
        } ?? false
        if !selectionExists {
            selectedDisplayID = displays.first { !$0.isMain && !$0.mirrored }?.id
        }
        guard session.phase == .live || session.phase == .ready else { return }
        guard session.outputArmed, let id = engine.audience.armedDisplayID else { return }
        let stillThere = displays.contains { $0.id == id && !$0.mirrored }
        if !stillThere {
            dispatch(.outputLost)
            status = "Proiettore scollegato. La finestra non è stata spostata sul Mac. Riarma quando è di nuovo in Estendi."
        }
    }

    private func audioChanged(_ name: String) {
        audioOutputName = name
        guard session.phase == .live || session.phase == .ready else { return }
        dispatch(.stopAudio)
        dispatch(.setPhase(.fault))
        status = "L'uscita audio è cambiata (\(name)). L'audio è fermo. Controlla l'impianto e conferma."
    }

    private func ensureBundledShow() {
        let destination = supportDirectory().appending(path: "Shows/Voci del Natale/Show.json")
        guard !FileManager.default.fileExists(atPath: destination.path),
              let bundled = Bundle.main.url(forResource: "VociDelNatale", withExtension: "json") else { return }
        try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.copyItem(at: bundled, to: destination)
        remember(destination)
    }

    private func storeImported(_ url: URL) -> String? {
        if let root = mediaRoot {
            let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
            if url.path.hasPrefix(prefix) {
                return String(url.path.dropFirst(prefix.count))
            }
        }
        let support = supportDirectory().path
        let owned = mediaRoot?.path.hasPrefix(support) == true || mediaRoot == nil
        guard owned else {
            status = "\(url.lastPathComponent) è fuori dalla cartella dello spettacolo: non copio dentro i media originali."
            return nil
        }
        let folder = (mediaRoot ?? (showURL?.deletingLastPathComponent() ?? supportDirectory()).appending(path: "Media"))
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if mediaRoot == nil { mediaRoot = folder }
        var destination = folder.appending(path: url.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            destination = folder.appending(path: "\(UUID().uuidString.prefix(4))-\(url.lastPathComponent)")
        }
        do {
            try FileManager.default.copyItem(at: url, to: destination)
        } catch {
            status = "Copia non riuscita."
            return nil
        }
        return destination.lastPathComponent
    }

    private func freshCueID(in show: ShowDocument) -> String {
        var number = show.cues.count + 1
        while show.cue(String(format: "C%03d", number)) != nil { number += 1 }
        return String(format: "C%03d", number)
    }

    private func supportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: "StageCue")
    }

    private var rootKey: String { "stagecue.root.\(showURL?.path ?? document.title)" }

    private func remember(_ url: URL) {
        recent.removeAll { $0 == url.path }
        recent.insert(url.path, at: 0)
        if recent.count > 8 { recent = Array(recent.prefix(8)) }
        UserDefaults.standard.set(recent, forKey: "stagecue.recent")
        if let saved = UserDefaults.standard.string(forKey: rootKey) {
            mediaRoot = URL(fileURLWithPath: saved, isDirectory: true)
        }
    }

    /// The saved folder is often the parent of the real files. Prefer the show
    /// library that actually contains REGIA 11-12 FINALE and the other media.
    private func resolveMediaRoot() {
        var candidates: [URL] = []
        if let saved = UserDefaults.standard.string(forKey: rootKey) {
            candidates.append(URL(fileURLWithPath: saved, isDirectory: true))
        }
        if let current = mediaRoot {
            candidates.append(current)
        }
        candidates.append(contentsOf: ShowFolderLocator.roots())
        var best: URL?
        var bestHits = -1
        var seen = Set<String>()
        for candidate in candidates {
            let path = candidate.standardizedFileURL.path
            guard seen.insert(path).inserted else { continue }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            let hits = MediaInspector.findings(show: document, root: candidate).filter(\.ok).count
            let betterHits = hits > bestHits
            let sameHitsPreferLibrary = hits == bestHits && hits > 0 && isShowLibrary(candidate) && best?.lastPathComponent.hasPrefix("Voci del Natale") != true
            if betterHits || sameHitsPreferLibrary {
                bestHits = hits
                best = candidate
            }
        }
        guard let best, bestHits > 0 else { return }
        mediaRoot = best
        UserDefaults.standard.set(best.path, forKey: rootKey)
    }

    private func isShowLibrary(_ url: URL) -> Bool {
        url.lastPathComponent.hasPrefix("Voci del Natale")
    }

    private func saveSession(interrupted: Bool) {
        guard let showURL else { return }
        let snapshot = SessionSnapshot(session: session, wasInterrupted: interrupted)
        let url = showURL.deletingLastPathComponent().appending(path: "Session.json")
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func readSnapshot(beside show: URL) -> SessionSnapshot? {
        let url = show.deletingLastPathComponent().appending(path: "Session.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SessionSnapshot.self, from: data)
    }
}

enum ShowFolderLocator {
    static func roots() -> [URL] {
        let stage = FileManager.default.homeDirectoryForCurrentUser.appending(path: "StageCue", directoryHint: .isDirectory)
        guard let enumerator = FileManager.default.enumerator(
            at: stage,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var found: [URL] = []
        while let url = enumerator.nextObject() as? URL {
            let name = url.lastPathComponent
            if name == "build" || name == "DerivedData" || name == ".git" {
                enumerator.skipDescendants()
                continue
            }
            guard name == "REGIA 11-12 FINALE" else { continue }
            found.append(url)
            var cursor = url.deletingLastPathComponent()
            for _ in 0..<8 {
                if cursor.lastPathComponent.hasPrefix("Voci del Natale") {
                    found.append(cursor)
                    break
                }
                let parent = cursor.deletingLastPathComponent()
                if parent.path == cursor.path { break }
                cursor = parent
            }
        }
        return found
    }
}

private extension NSImage {
    func resized(max edge: CGFloat) -> NSImage? {
        let scale = min(1, edge / Swift.max(size.width, size.height))
        let target = NSSize(width: size.width * scale, height: size.height * scale)
        let image = NSImage(size: target)
        image.lockFocus()
        draw(in: NSRect(origin: .zero, size: target), from: .zero, operation: .copy, fraction: 1)
        image.unlockFocus()
        return image
    }
}

final class CueLog {
    private let url: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "StageCue/Logs")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appending(path: "session.jsonl")
    }

    func write(_ event: String, cue: String?, scene: String?) {
        let row: [String: String] = [
            "t": ISO8601DateFormatter().string(from: Date()),
            "e": event,
            "cue": cue ?? "",
            "scene": scene ?? ""
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: row) else { return }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 1_000_000 {
            let backup = url.appendingPathExtension("1")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: url, to: backup)
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.write(Data([0x0A]))
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }
}
