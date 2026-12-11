import AppKit
import AVFoundation
import StageCueKit
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.route {
            case .home: HomeView()
            case .editor: EditorView()
            case .preflight: PreflightView()
            case .live: LiveConsoleView()
            }
        }
        .frame(minWidth: 1024, minHeight: 650)
        .background(Booth.background)
        .foregroundStyle(Booth.ink)
        .preferredColorScheme(.dark)
        .tint(Booth.amber)
        .onAppear { model.start() }
    }
}

struct HomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Text(model.document.title == "Nuovo spettacolo" ? "Voci del Natale" : model.document.title)
                .font(.boothTitle)
                .padding(.horizontal, 64)
            Text("Cappella del Tempio")
                .font(.title3)
                .foregroundStyle(Booth.muted)
                .padding(.horizontal, 64)
                .padding(.top, 8)
            Text("Porte alle 19:00  ·  Inizio alle 19:30")
                .font(.body)
                .foregroundStyle(Booth.muted)
                .padding(.horizontal, 64)
                .padding(.top, 4)
            BoothButton(title: "Apri lo spettacolo", prominent: true) { model.openBundled() }
                .padding(.horizontal, 64)
                .padding(.top, 36)
            HStack(spacing: 22) {
                Button("Nuovo") { model.newShow() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.muted)
                Button("Apri un altro…") { openProject() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.muted)
            }
            .padding(.horizontal, 64)
            .padding(.top, 18)
            if !model.recent.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.recent, id: \.self) { path in
                        Button {
                            model.open(url: URL(fileURLWithPath: path))
                        } label: {
                            Text(URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent)
                                .font(.body)
                                .foregroundStyle(Booth.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 64)
                .padding(.top, 36)
            }
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func openProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.open(url: url)
    }
}

struct PreflightView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let blocking = model.preflightIssues().filter { $0.severity == .blocking }
        let missing = missingPieces
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.document.title)
                        .font(.boothTitle)
                    Text(headline(blocking: blocking, missing: missing))
                        .font(.title3)
                        .foregroundStyle(Booth.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if model.recovered {
                    Text("Lo spettacolo si era interrotto. Lo schermo è nero e non parte niente da solo.")
                        .font(.body)
                        .foregroundStyle(Booth.ink)
                }
                if !missing.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(missing, id: \.id) { piece in
                            HStack {
                                Text(piece.title)
                                    .font(.body)
                                Spacer()
                                Button("Salta") { model.exclude(piece.id) }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(Booth.muted)
                            }
                        }
                    }
                }
                if model.displays.contains(where: \.mirrored) {
                    Text("Gli schermi sono duplicati. In Impostazioni di Sistema scegli Estendi.")
                        .font(.body)
                }
                if model.displays.contains(where: { !$0.isMain }) {
                    Picker("Schermo", selection: Binding(get: { model.selectedDisplayID }, set: { model.selectedDisplayID = $0 })) {
                        Text("Scegli lo schermo").tag(UInt32?.none)
                        ForEach(model.displays) { display in
                            Text(display.isMain ? "Questo Mac" : display.name)
                                .tag(Optional(display.id))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 280, alignment: .leading)
                }
                HStack(spacing: 18) {
                    if let primary = primaryAction(blocking: blocking) {
                        BoothButton(title: primary.title, prominent: true, action: primary.action)
                    }
                    Button(model.session.testPatternOn ? "Ferma l’immagine" : "Prova immagine") {
                        model.session.testPatternOn ? model.stopTestPattern() : model.runTestPattern()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.muted)
                    Button(model.session.audioTestOn ? "Ferma il suono" : "Prova suono") {
                        model.session.audioTestOn ? model.stopAudioTest() : model.runAudioTest()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.muted)
                }
            }
            .padding(.horizontal, 64)
            .frame(maxWidth: 760, alignment: .leading)
            Spacer()
            HStack {
                Button("Modifica") { model.dispatch(.setPhase(.editing)) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.muted)
                Spacer()
                if primaryAction(blocking: blocking)?.title == "Inizia" {
                    Button("Prova senza pubblico") { model.startRehearsal() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Booth.muted)
                } else if blocking.isEmpty {
                    Button("Inizia con il proiettore") { model.startOnProjector() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Booth.muted)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
        }
    }

    private var missingPieces: [(id: String, title: String)] {
        var seen = Set<String>()
        var rows: [(id: String, title: String)] = []
        for row in model.findings where !row.ok && row.role != "riserva" {
            guard let cue = model.document.cue(row.cueID) else { continue }
            guard cue.enabled, cue.availability != .placeholder else { continue }
            if model.session.marks[cue.id] == .excluded { continue }
            guard seen.insert(cue.id).inserted else { continue }
            rows.append((cue.id, cue.title))
        }
        return rows
    }

    private func headline(blocking: [PreflightIssue], missing: [(id: String, title: String)]) -> String {
        if model.mediaRoot == nil { return "Collega i file dello spettacolo." }
        if !missing.isEmpty { return "Manca qualcosa." }
        if !blocking.isEmpty { return plain(blocking[0]) }
        if model.displays.contains(where: { !$0.isMain && !$0.mirrored }) {
            return "Pronto per la sala."
        }
        return "Pronto per una prova su questo Mac."
    }

    private func plain(_ issue: PreflightIssue) -> String {
        if issue.id == "root" { return "Collega i file dello spettacolo." }
        if issue.id == "mirror" { return "Gli schermi sono duplicati." }
        if issue.id == "test" { return "Ferma la prova prima di iniziare." }
        if let id = issue.cueID, let cue = model.document.cue(id) { return cue.title }
        return "C’è qualcosa che impedisce di iniziare."
    }

    private func primaryAction(blocking: [PreflightIssue]) -> (title: String, action: () -> Void)? {
        if !blocking.isEmpty { return nil }
        if model.displays.contains(where: { !$0.isMain && !$0.mirrored }), model.selectedDisplayID != nil {
            return ("Inizia", { model.startOnProjector() })
        }
        return ("Prova senza pubblico", { model.startRehearsal() })
    }
}

struct LiveConsoleView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let banner = attention {
                Text(banner)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(Booth.raised)
            }
            GeometryReader { geo in
                let wide = geo.size.width >= 1180
                HStack(spacing: 0) {
                    sidebar.frame(width: 280)
                    center
                    if model.stagePanelOpen && wide {
                        StageManagerPanel().frame(width: 320)
                    }
                }
                .overlay(alignment: .trailing) {
                    if model.stagePanelOpen && !wide {
                        StageManagerPanel()
                            .frame(width: 320)
                            .background(Booth.panel)
                    }
                }
            }
            footer
        }
        .background(Booth.background)
        .onAppear { model.refreshThumbnail() }
        .onChange(of: model.session.armedCueID) { _, _ in model.refreshThumbnail() }
    }

    private var attention: String? {
        switch model.session.phase {
        case .fault:
            return "L’audio si è interrotto. Controlla l’impianto, poi conferma."
        case .suspended:
            return "Il proiettore non c’è più. Ricollegalo, poi riapri l’uscita."
        default:
            return nil
        }
    }

    private var topBar: some View {
        HStack(spacing: 16) {
            if let scene = model.currentScene {
                Text(scene.title)
                    .font(.headline)
                    .lineLimit(1)
            }
            Spacer()
            if model.session.rehearsalWithoutOutput {
                Text("Prova")
                    .font(.callout)
                    .foregroundStyle(Booth.muted)
            }
            Button(model.stagePanelOpen ? "Nascondi" : "Note") {
                model.stagePanelOpen.toggle()
            }
            .buttonStyle(.plain)
            .foregroundStyle(Booth.muted)
            .help("Note di scena. Non manda in onda nulla.")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let cues = model.document.cues
                    ForEach(Array(cues.enumerated()), id: \.element.id) { index, cue in
                        if index == 0 || cues[index - 1].section != cue.section {
                            Text(cue.section)
                                .font(.caption)
                                .foregroundStyle(Booth.muted)
                                .padding(.horizontal, 18)
                                .padding(.top, 18)
                                .padding(.bottom, 4)
                        }
                        CueRow(cue: cue)
                    }
                }
                .padding(.bottom, 12)
            }
            if model.session.selectedCueID != nil, model.session.selectedCueID != model.session.armedCueID {
                Button("Poi questo") { model.dispatch(.armSelected) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.amber)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)
                    .help("Prepara il passaggio scelto. Non lo manda in onda.")
            }
        }
    }

    private var center: some View {
        HStack(alignment: .top, spacing: 20) {
            monitor("Adesso", tint: Booth.tally, caption: nowTitle, detail: nowDetail) {
                ProgramSurface(
                    player: model.previewLive ? model.engine.videoPlayer : nil,
                    image: model.engine.currentImage
                )
                .background(Color.black)
            }
            monitor("Dopo", tint: Booth.amber, caption: armedCue?.title ?? "Fine", detail: nextDetail) {
                nextPicture
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 8)
        .id(model.previewRevision)
    }

    private func monitor<Picture: View>(_ title: String, tint: Color, caption: String, detail: String, @ViewBuilder picture: () -> Picture) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(tint)
            picture()
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .overlay(Rectangle().stroke(tint.opacity(0.85), lineWidth: 2))
            Text(caption)
                .font(.title3)
                .lineLimit(2)
            Text(detail)
                .font(.body)
                .foregroundStyle(Booth.muted)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var nextPicture: some View {
        if let cue = armedCue, cue.visual.action != .black, let image = model.thumbnails[cue.id] {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Color.black
        }
    }

    private var armedCue: Cue? {
        model.session.armedCueID.flatMap { model.document.cue($0) }
    }

    private var nowDetail: String {
        if let sound = soundLine { return "\(onAirCaption)  ·  \(sound)" }
        return onAirCaption
    }

    private var nowTitle: String {
        switch model.session.visual {
        case .black:
            return "Nero"
        case .loading(let id), .playing(let id), .paused(let id), .held(let id), .error(let id, _):
            return model.document.cue(id)?.title ?? "In onda"
        }
    }

    private var nextDetail: String {
        guard let cue = armedCue else { return "Scaletta finita." }
        if cue.visual.action == .keep { return "L’immagine resta. \(ShowCopy.clean(cue.trigger))" }
        if cue.visual.action == .black { return "Diventa nero. \(ShowCopy.clean(cue.trigger))" }
        let hint = ShowCopy.clean(cue.stopHint)
        let when = ShowCopy.clean(cue.trigger)
        return hint.isEmpty ? when : "\(when) \(hint)"
    }

    private var onAirCaption: String {
        switch model.session.visual {
        case .black: return "Nero"
        case .loading: return "Un momento"
        case .playing: return remaining
        case .paused: return "In pausa"
        case .held: return "Fermo sull’ultima immagine"
        case .error: return "Non parte"
        }
    }

    private var remaining: String {
        guard model.currentDuration > 0 else { return "In onda" }
        let left = max(0, model.currentDuration - model.currentTime)
        return Self.clock.string(from: left).map { "Ancora \($0)" } ?? "In onda"
    }

    private var soundLine: String? {
        var parts: [String] = []
        if case .playing = model.session.music { parts.append("Musica") }
        if case .fading = model.session.music { parts.append("Musica in chiusura") }
        if case .playing = model.session.effect { parts.append("Effetto") }
        if case .fading = model.session.effect { parts.append("Effetto in chiusura") }
        if model.session.videoSilenced { parts.append("Filmato senza audio") }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }

    private var footer: some View {
        HStack(spacing: 16) {
            Button("Nero") { model.dispatch(.black) }
                .buttonStyle(.plain)
                .help("Immagine nera. La musica indipendente resta.")
            Button("Ferma") { model.dispatch(.stopAll) }
                .buttonStyle(.plain)
                .foregroundStyle(Booth.muted)
                .help("Nero e silenzio. Non avanza.")
            Button(model.session.videoPaused ? "Riprendi" : "Pausa") { model.dispatch(.togglePause) }
                .buttonStyle(.plain)
                .foregroundStyle(Booth.muted)
                .help("Mette in pausa solo il filmato.")
            Button("Silenzio") { model.dispatch(.stopAudio) }
                .buttonStyle(.plain)
                .foregroundStyle(Booth.muted)
                .help("Ferma musica ed effetti. L’immagine resta.")
            Spacer(minLength: 12)
            prominent
            Spacer(minLength: 12)
            VolumeSlider()
            Button(model.session.muted ? "Suono no" : "Suono") { model.dispatch(.setMuted(!model.session.muted)) }
                .buttonStyle(.plain)
                .foregroundStyle(Booth.muted)
            Menu {
                Button("Salta") { model.dispatch(.skipArmed) }
                Button("Ripeti") { model.dispatch(.replay) }
                Divider()
                Button("Chiudi lo spettacolo") { confirmEnd() }
            } label: {
                Text("Altro")
                    .foregroundStyle(Booth.muted)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var prominent: some View {
        if model.session.phase == .suspended {
            BoothButton(title: "Riapri", prominent: true) { model.rearmOutput() }
        } else if model.session.phase == .fault {
            BoothButton(title: "Audio a posto", prominent: true) { model.confirmAudioReady() }
        } else {
            Button { model.dispatch(.go) } label: {
                Text("Vai")
                    .font(.boothGO)
                    .frame(minWidth: 220, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .tint(Booth.amber)
            .foregroundStyle(.black)
            .disabled(model.session.armedCueID == nil)
            .help("Una pressione, un passaggio. Non cambia scena.")
            .accessibilityLabel("Vai")
            .accessibilityHint(armedCue?.title ?? "Scaletta finita")
        }
    }

    private func confirmEnd() {
        let alert = NSAlert()
        alert.messageText = "Chiudere lo spettacolo?"
        alert.informativeText = "Lo schermo diventa nero e l’audio si ferma."
        alert.addButton(withTitle: "Chiudi")
        alert.addButton(withTitle: "Resta")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.dispatch(.endShow)
        model.desk = .home
    }

    private static let clock: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.zeroFormattingBehavior = .pad
        return formatter
    }()
}

struct CueRow: View {
    @Environment(AppModel.self) private var model
    let cue: Cue

    private var armed: Bool { model.session.armedCueID == cue.id }

    var body: some View {
        let selected = model.session.selectedCueID == cue.id
        Button {
            model.dispatch(.select(cue.id))
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(dot)
                    .frame(width: 6, height: 6)
                    .opacity(showDot ? 1 : 0)
                Text(cue.title)
                    .font(.body)
                    .foregroundStyle(rowColor)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            .background(selected ? Booth.raised : Color.clear)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(cue.title), \(mark)")
        .opacity(cue.enabled && cue.availability != .placeholder ? 1 : 0.38)
    }

    private var showDot: Bool {
        armed || onAir || model.session.marks[cue.id] == .error
    }

    private var dot: Color {
        if onAir { return Booth.tally }
        if model.session.marks[cue.id] == .error { return Booth.tally }
        return Booth.amber
    }

    private var onAir: Bool {
        switch model.session.visual {
        case .playing(let id), .paused(let id), .held(let id), .loading(let id):
            return id == cue.id
        default:
            return false
        }
    }

    private var rowColor: Color {
        if onAir { return Booth.ink }
        if armed { return Booth.amber }
        if model.session.marks[cue.id] == .completed { return Booth.muted }
        return Booth.ink
    }

    private var mark: String {
        if model.session.marks[cue.id] == .excluded { return "Saltato" }
        if !cue.enabled || cue.availability == .placeholder { return "Spento" }
        if onAir { return "In onda" }
        if armed { return "Prossimo" }
        return "In scaletta"
    }
}

struct StageManagerPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let scene = model.currentScene {
                        VStack(alignment: .leading, spacing: 6) {
                            if let time = scene.indicativeTime, !time.isEmpty {
                                Text(time)
                                    .font(.callout)
                                    .foregroundStyle(Booth.amber)
                            }
                            Text(scene.title)
                                .font(.title2)
                            if !scene.sceneDescription.isEmpty {
                                Text(ShowCopy.clean(scene.sceneDescription))
                                    .font(.body)
                                    .foregroundStyle(Booth.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if scene.needsConfirmation {
                            let note = ShowCopy.clean(scene.confirmationNote)
                            if !note.isEmpty {
                                Text(note)
                                    .font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        notes(scene)
                        if !scene.checklist.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(scene.checklist) { item in
                                    let text = ShowCopy.clean(item.text)
                                    if !text.isEmpty {
                                        Button {
                                            model.dispatch(.toggleCheck(item.id))
                                        } label: {
                                            HStack(alignment: .top, spacing: 8) {
                                                Image(systemName: model.session.checkedItemIDs.contains(item.id) ? "checkmark.square" : "square")
                                                    .foregroundStyle(Booth.muted)
                                                Text(text)
                                                    .font(.callout)
                                                    .multilineTextAlignment(.leading)
                                                    .foregroundStyle(model.session.checkedItemIDs.contains(item.id) ? Booth.muted : Booth.ink)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(text)
                                    }
                                }
                            }
                        }
                        if !scene.props.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(scene.props) { prop in
                                    Text(propLine(prop))
                                        .font(.callout)
                                        .foregroundStyle(Booth.muted)
                                }
                            }
                        }
                    }
                    if let next = model.nextScene {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Poi")
                                .font(.caption)
                                .foregroundStyle(Booth.muted)
                            Text(next.title)
                                .font(.body)
                            if let time = next.indicativeTime, !time.isEmpty {
                                Text(time)
                                    .font(.caption)
                                    .foregroundStyle(Booth.muted)
                            }
                        }
                    }
                }
                .padding(22)
            }
            HStack {
                Button("Indietro") { model.dispatch(.retreatScene) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.muted)
                    .help("Scena precedente. Audio e video restano come sono.")
                Spacer()
                Button("Avanti") { model.dispatch(.advanceScene) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.ink)
                    .help("Scena successiva. Audio e video restano come sono.")
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .background(Booth.panel)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func notes(_ scene: StageCueKit.Scene) -> some View {
        let rows: [(String, String)] = [
            ("Quando", scene.startSignal),
            ("Fine", scene.endSignal),
            ("Entrata", scene.entrance),
            ("Uscita", scene.exit),
            ("Luci", scene.lightingNotes),
            ("Microfoni", scene.micNotes),
            ("Effetti", scene.effectsNotes)
        ]
        let filled = rows.compactMap { label, value -> (String, String)? in
            let text = ShowCopy.clean(value)
            return text.isEmpty ? nil : (label, text)
        }
        if !filled.isEmpty || !scene.artists.isEmpty || !scene.narrators.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if !scene.artists.isEmpty {
                    Text(scene.artists.joined(separator: ", "))
                        .font(.callout)
                }
                if !scene.narrators.isEmpty {
                    Text(scene.narrators.joined(separator: ", "))
                        .font(.callout)
                        .foregroundStyle(Booth.muted)
                }
                ForEach(filled, id: \.0) { label, text in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label)
                            .font(.caption)
                            .foregroundStyle(Booth.muted)
                        Text(text)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func propLine(_ prop: PropItem) -> String {
        let phase: String
        switch prop.phase {
        case .prepare: phase = "Preparare"
        case .place: phase = "In scena"
        case .strike: phase = "Via"
        }
        if let who = prop.assignee, !who.isEmpty {
            return "\(phase) \(prop.name), \(who)"
        }
        return "\(phase) \(prop.name)"
    }
}

struct VolumeSlider: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let gain = model.session.masterGain
        let percent = Int((gain * 100).rounded())
        HStack(spacing: 8) {
            Slider(value: Binding(
                get: { model.session.masterGain },
                set: { model.dispatch(.setMasterGain($0)) }
            ), in: 0...MasterGain.maximum) { Text("Volume") }
                .frame(minWidth: 280, maxWidth: 420)
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        let travel = max(geo.size.width - 16, 1)
                        let x = 8 + travel * CGFloat(MasterGain.unity / MasterGain.maximum)
                        Rectangle()
                            .fill(Booth.ink.opacity(0.7))
                            .frame(width: 1, height: 12)
                            .position(x: x, y: geo.size.height / 2)
                            .allowsHitTesting(false)
                    }
                }
                .accessibilityLabel("Volume")
                .accessibilityValue("\(percent) percento")
            Text("\(percent)%")
                .font(.callout.monospacedDigit())
                .foregroundStyle(gain > MasterGain.unity + 0.01 ? Booth.amber : Booth.muted)
                .frame(width: 48, alignment: .trailing)
        }
        .help("100% è il volume normale. Oltre, alza ancora.")
    }
}

enum ShowCopy {
    static func clean(_ text: String) -> String {
        var value = text
        let patterns = [
            #"\b[PSB]\d{2,3}\b"#,
            #"\bD\d+\b"#,
            #"\S+\.(mp4|mov|m4v|mp3|wav|m4a|png|jpg|jpeg|json|txt)"#
        ]
        for pattern in patterns {
            value = value.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        value = value.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: #"\s+([,.;:])"#, with: "$1", options: .regularExpression)
        value = value.replacingOccurrences(of: #"([,.;:]){2,}"#, with: "$1", options: .regularExpression)
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
