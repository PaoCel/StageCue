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
            HStack {
                Text("STAGECUE")
                    .font(.boothMark)
                    .foregroundStyle(Booth.amber)
                Spacer()
                Text("Regia")
                    .font(.boothSection)
                    .foregroundStyle(Booth.muted)
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            Rectangle().fill(Booth.amber).frame(height: 2).padding(.horizontal, 28).padding(.top, 10)
            Text("Voci del Natale")
                .font(.boothTitle)
                .padding(.horizontal, 28)
                .padding(.top, 18)
            Text("Cappella del Tempio · porte 19:00 · inizio 19:30")
                .font(.body)
                .foregroundStyle(Booth.muted)
                .padding(.horizontal, 28)
                .padding(.top, 4)
            HStack(spacing: 10) {
                BoothButton(title: "Apri Voci del Natale", prominent: true) { model.openBundled() }
                BoothButton(title: "Nuovo spettacolo") { model.newShow() }
                BoothButton(title: "Apri progetto…") { openProject() }
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            Text("RECENTI")
                .font(.boothSection)
                .foregroundStyle(Booth.muted)
                .padding(.horizontal, 28)
                .padding(.top, 28)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.recent.isEmpty {
                        Text("Nessuno spettacolo recente.")
                            .foregroundStyle(Booth.muted)
                            .padding(.horizontal, 28)
                            .padding(.vertical, 12)
                    }
                    ForEach(model.recent, id: \.self) { path in
                        Button {
                            model.open(url: URL(fileURLWithPath: path))
                        } label: {
                            HStack {
                                Text(URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent)
                                    .font(.body)
                                Spacer()
                                Text("Apri")
                                    .font(.boothSection)
                                    .foregroundStyle(Booth.amber)
                            }
                            .padding(.horizontal, 28)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().background(Booth.line).padding(.leading, 28)
                    }
                }
            }
            Text(model.status)
                .font(.callout)
                .foregroundStyle(Booth.muted)
                .padding(28)
        }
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
        let issues = model.preflightIssues()
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.recovered {
                        note("Ripristino dopo un'interruzione. Lo schermo resta nero e niente parte da solo.")
                    }
                    step("1", "Media") {
                        Text(model.mediaRoot?.lastPathComponent ?? "Cartella non collegata")
                        Text(model.scanNote).foregroundStyle(Booth.muted)
                        BoothButton(title: "Collega cartella") { model.chooseMediaRoot() }
                        ForEach(model.findings.filter { !$0.ok }) { row in
                            HStack {
                                Text("\(row.cueID) \(row.file) — \(row.detail)")
                                Spacer()
                                Button("Escludi") { model.exclude(row.cueID) }
                            }
                            .font(.callout)
                        }
                    }
                    step("2", "Proiettore") {
                        if model.displays.contains(where: \.mirrored) {
                            note("Gli schermi sono duplicati. Impostazioni di Sistema > Schermi > Estendi.")
                        }
                        Picker("Uscita", selection: Binding(get: { model.selectedDisplayID }, set: { model.selectedDisplayID = $0 })) {
                            Text("Nessuna").tag(UInt32?.none)
                            ForEach(model.displays) { display in
                                Text("\(display.name) \(display.width)×\(display.height)\(display.isMain ? " · interno" : "")")
                                    .tag(Optional(display.id))
                            }
                        }
                        .labelsHidden()
                        HStack {
                            BoothButton(title: "Test immagine") { model.runTestPattern() }
                            if model.session.testPatternOn {
                                BoothButton(title: "Ferma test", prominent: true) { model.stopTestPattern() }
                            }
                        }
                        Text("Il test chiede conferma che il pubblico non sia in sala.")
                            .font(.callout)
                            .foregroundStyle(Booth.muted)
                    }
                    step("3", "Audio") {
                        Text("Uscita di sistema: \(model.audioOutputName)")
                        Text("Il volume dell'app non è il volume dell'impianto. Parti basso.")
                            .font(.callout)
                            .foregroundStyle(Booth.muted)
                        HStack {
                            BoothButton(title: "Tono di prova") { model.runAudioTest() }
                            if model.session.audioTestOn {
                                BoothButton(title: "Ferma tono", prominent: true) { model.stopAudioTest() }
                            }
                        }
                    }
                    step("4", "Decisioni aperte") {
                        let warnings = issues.filter { $0.severity == .warning }
                        if warnings.isEmpty {
                            Text("Nessun avviso.").foregroundStyle(Booth.muted)
                        }
                        ForEach(warnings) { issue in
                            Text(issue.message).font(.callout)
                        }
                    }
                    step("5", "Errori che bloccano") {
                        let blocking = issues.filter { $0.severity == .blocking }
                        if blocking.isEmpty {
                            Text("Nessun blocco.").foregroundStyle(Booth.moss)
                        }
                        ForEach(blocking) { issue in
                            Text(issue.message).font(.callout)
                        }
                    }
                }
                .padding(24)
            }
            HStack {
                Button("Modifica") { model.dispatch(.setPhase(.editing)) }
                Spacer()
                Text(model.status).font(.callout).foregroundStyle(Booth.muted).lineLimit(2)
                BoothButton(title: "Prova senza proiettore") { model.startRehearsal() }
                BoothButton(title: "Inizia spettacolo", prominent: true) { model.startOnProjector() }
            }
            .padding(16)
            .background(Booth.panel)
        }
    }

    private var header: some View {
        HStack {
            Text("STAGECUE").font(.boothMark).foregroundStyle(Booth.amber)
            Text(model.document.title).font(.headline)
            Spacer()
            Text("Preparazione").foregroundStyle(Booth.muted)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Booth.panel)
    }

    private func step<Content: View>(_ number: String, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(number)  \(title)").font(.boothSection).foregroundStyle(Booth.amber)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Booth.raised)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Booth.raised)
    }
}

struct LiveConsoleView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            topBar
            GeometryReader { geo in
                let wide = geo.size.width >= 1180
                HStack(spacing: 0) {
                    sidebar.frame(width: geo.size.width < 1100 ? 280 : 320)
                    Rectangle().fill(Booth.line).frame(width: 1)
                    center
                    if model.stagePanelOpen && wide {
                        Rectangle().fill(Booth.line).frame(width: 1)
                        StageManagerPanel().frame(width: 300)
                    }
                }
                .overlay(alignment: .trailing) {
                    if model.stagePanelOpen && !wide {
                        StageManagerPanel()
                            .frame(width: 300)
                            .background(Booth.panel)
                    }
                }
            }
            footer
        }
        .background(Booth.background)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Text("STAGECUE").font(.boothMark).foregroundStyle(Booth.amber)
            Text(model.document.title).font(.headline).lineLimit(1)
            Spacer()
            if let scene = model.currentScene {
                Text("\(scene.id) \(scene.title)")
                    .font(.boothCue)
                    .lineLimit(1)
            }
            Text(model.session.outputArmed ? "Proiettore armato" : "Senza proiettore")
                .font(.callout)
            Text(model.audioOutputName).font(.callout).foregroundStyle(Booth.muted).lineLimit(1)
            Text(phaseLabel).font(.callout.weight(.semibold)).foregroundStyle(Booth.amber)
            Button(model.stagePanelOpen ? "Chiudi palco" : "Palco") {
                model.stagePanelOpen.toggle()
            }
            .help("Apre il pannello del direttore di scena. Non manda in onda nulla.")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Booth.panel)
    }

    private var phaseLabel: String {
        switch model.session.phase {
        case .live: return "LIVE"
        case .ready: return "PRONTO"
        case .fault: return "AUDIO"
        case .suspended: return "SOSPESO"
        default: return model.session.phase.rawValue.uppercased()
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Cerca cue", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(10)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let cues = filtered
                    ForEach(Array(cues.enumerated()), id: \.element.id) { index, cue in
                        if index == 0 || cues[index - 1].section != cue.section {
                            Text(cue.section.uppercased())
                                .font(.boothSection)
                                .foregroundStyle(Booth.muted)
                                .padding(.horizontal, 12)
                                .padding(.top, 10)
                        }
                        CueRow(cue: cue)
                    }
                }
            }
            HStack {
                Button("Arma") { model.dispatch(.armSelected) }
                    .help("Invio. Cambia il prossimo cue, non lo manda in onda.")
                Button("Salta") { model.dispatch(.skipArmed) }
                Button("Ripeti") { model.dispatch(.replay) }
            }
            .padding(8)
        }
        .background(Booth.panel)
    }

    private var filtered: [Cue] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return model.document.cues }
        return model.document.cues.filter {
            $0.id.localizedStandardContains(text) || $0.title.localizedStandardContains(text) || $0.section.localizedStandardContains(text)
        }
    }

    private var center: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                previewColumn(title: "IN ONDA", player: model.previewLive ? model.engine.videoPlayer : nil, image: model.engine.currentImage, caption: onAirCaption)
                if !model.stagePanelOpen {
                    previewColumn(title: "PROSSIMO", player: nil, image: nextThumb, caption: nextCaption)
                }
            }
            .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                Text("QUANDO PREMERE GO")
                    .font(.boothSection)
                    .foregroundStyle(Booth.amber)
                Text(model.session.armedCueID.flatMap { model.document.cue($0)?.trigger } ?? "Nessun cue armato.")
                    .font(.boothPrompt)
                    .fixedSize(horizontal: false, vertical: true)
                if let hint = model.session.armedCueID.flatMap({ model.document.cue($0)?.stopHint }), !hint.isEmpty {
                    Text("DOPO: \(hint)").font(.callout).foregroundStyle(Booth.muted)
                }
                audioLine
                Text(model.status).font(.callout).foregroundStyle(Booth.muted).lineLimit(2)
            }
        }
        .padding(14)
        .id(model.previewRevision)
    }

    private func previewColumn(title: String, player: AVPlayer?, image: NSImage?, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.boothSection).foregroundStyle(title == "IN ONDA" ? Booth.tally : Booth.muted)
            ProgramSurface(player: player, image: image)
                .background(Color.black)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(Rectangle().stroke(Booth.line, lineWidth: 1))
            Text(caption).font(.boothCue).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var onAirCaption: String {
        switch model.session.visual {
        case .black: return "Nero"
        case .loading(let id): return "\(id) · carico"
        case .playing(let id): return timeCaption(id)
        case .paused(let id): return "\(id) · in pausa"
        case .held(let id): return "\(id) · fermo sull'ultimo frame"
        case .error(let id, let message): return "\(id) · \(message)"
        }
    }

    private func timeCaption(_ id: String) -> String {
        guard model.currentDuration > 0 else { return "\(id) · in onda" }
        let left = max(0, model.currentDuration - model.currentTime)
        return "\(id) · \(Self.clock.string(from: left) ?? "")"
    }

    private var nextCaption: String {
        guard let id = model.session.armedCueID, let cue = model.document.cue(id) else { return "Fine scaletta" }
        return "\(id) · \(cue.title)"
    }

    private var nextThumb: NSImage? {
        guard let id = model.session.armedCueID else { return nil }
        return model.thumbnails[id]
    }

    private var audioLine: some View {
        HStack(spacing: 12) {
            channel("Musica", model.session.music)
            channel("Effetto", model.session.effect)
            if model.session.videoSilenced { Text("Video in muto").font(.callout) }
        }
    }

    private func channel(_ name: String, _ state: ChannelProgram) -> some View {
        let label: String
        switch state {
        case .idle: label = "\(name): fermo"
        case .playing(let id): label = "\(name) attiva: \(id)"
        case .fading(let id): label = "\(name) in chiusura: \(id)"
        }
        return Text(label).font(.callout)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            transport("NERO", help: "N. Nero e audio del video fermi. La musica indipendente resta.") { model.dispatch(.black) }
            transport("STOP TUTTO", help: "Esc. Nero, silenzio, non avanza.") { model.dispatch(.stopAll) }
            transport(model.session.videoPaused ? "RIPRENDI" : "PAUSA", help: "Pausa solo il video, non la musica indipendente.") { model.dispatch(.togglePause) }
            Button { model.dispatch(.go) } label: {
                Text(model.goLabel)
                    .font(.boothGO)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent)
            .tint(Booth.amber)
            .foregroundStyle(.black)
            .disabled(model.session.armedCueID == nil)
            .help("Spazio o freccia destra. Una pressione, un cue. Non cambia scena.")
            .accessibilityLabel("Vai")
            .accessibilityHint(model.goLabel)
            transport("STOP AUDIO", help: "S. Ferma musica ed effetti e silenzia il video, l'immagine resta.") { model.dispatch(.stopAudio) }
            Slider(value: Binding(
                get: { model.session.masterGain },
                set: { model.dispatch(.setMasterGain($0)) }
            ), in: 0...1) { Text("Volume") }
                .frame(width: 90)
            Button(model.session.muted ? "MUTO" : "AUDIO") { model.dispatch(.setMuted(!model.session.muted)) }
            if model.session.phase == .suspended {
                Button("Riarma") { model.rearmOutput() }
            }
            if model.session.phase == .fault {
                Button("Audio ok") { model.confirmAudioReady() }
            }
            Button("Chiudi") { confirmEnd() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Booth.panel)
    }

    private func transport(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .help(help)
            .frame(minHeight: 44)
    }

    private func confirmEnd() {
        let alert = NSAlert()
        alert.messageText = "Chiudere lo spettacolo?"
        alert.informativeText = "Schermo nero, audio fermo, proiettore chiuso."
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

    var body: some View {
        let selected = model.session.selectedCueID == cue.id
        let armed = model.session.armedCueID == cue.id
        Button {
            model.dispatch(.select(cue.id))
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(cue.id)  \(cue.title)")
                        .font(.boothCue)
                        .foregroundStyle(cue.enabled ? Booth.ink : Booth.muted)
                    Text(mark)
                        .font(.caption)
                        .foregroundStyle(Booth.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? Booth.raised : Color.clear)
            .overlay(alignment: .leading) {
                if armed { Rectangle().fill(Booth.amber).frame(width: 3) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(cue.id) \(cue.title), \(mark)")
    }

    private var symbol: String {
        if model.session.marks[cue.id] == .excluded { return "minus.circle" }
        if !cue.enabled || cue.availability == .placeholder { return "circle.dashed" }
        if playingID != nil { return "dot.radiowaves.left.and.right" }
        if loadingID == cue.id { return "hourglass" }
        if model.session.armedCueID == cue.id { return "arrow.right.circle" }
        switch model.session.marks[cue.id] {
        case .completed: return "checkmark"
        case .skipped: return "forward.end"
        case .error: return "exclamationmark.triangle"
        case .excluded, .none: return "circle"
        }
    }

    private var playingID: String? {
        switch model.session.visual {
        case .playing(let id), .paused(let id), .held(let id):
            return id == cue.id ? id : nil
        default:
            return nil
        }
    }

    private var loadingID: String? {
        if case .loading(let id) = model.session.visual { return id }
        return nil
    }

    private var mark: String {
        if model.session.marks[cue.id] == .excluded { return "Escluso" }
        if cue.availability == .placeholder { return "Segnaposto" }
        if !cue.enabled { return "Spento" }
        switch model.session.visual {
        case .playing(let id) where id == cue.id: return "In onda"
        case .paused(let id) where id == cue.id: return "In pausa"
        case .held(let id) where id == cue.id: return "Ultimo frame"
        case .loading(let id) where id == cue.id: return "In caricamento"
        case .error(let id, _): return id == cue.id ? "Errore" : "Pronto"
        default: break
        }
        if model.session.armedCueID == cue.id { return "Prossimo" }
        switch model.session.marks[cue.id] {
        case .completed: return "Fatto"
        case .skipped: return "Saltato"
        case .error: return "Errore"
        case .excluded: return "Escluso"
        case .none: return "Pronto"
        }
    }

    private var tint: Color {
        if model.session.armedCueID == cue.id { return Booth.amber }
        if case .playing(let id) = model.session.visual, id == cue.id { return Booth.tally }
        return Booth.muted
    }
}

struct StageManagerPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("PALCO").font(.boothSection).foregroundStyle(Booth.amber)
                Spacer()
                Button("Chiudi") { model.stagePanelOpen = false }
                    .font(.callout)
            }
            .padding(12)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Avanza scena non tocca audio né video, e non preme GO.")
                        .font(.callout)
                        .foregroundStyle(Booth.muted)
                    sceneBlock("ADESSO", model.currentScene)
                    sceneBlock("DOPO", model.nextScene)
                    if let scene = model.currentScene {
                        if scene.needsConfirmation {
                            Text("DA CONFERMARE")
                                .font(.boothSection)
                                .foregroundStyle(Booth.tally)
                            Text(scene.confirmationNote).font(.callout)
                        }
                        labeled("Attacco", scene.startSignal)
                        labeled("Fine", scene.endSignal)
                        labeled("Entrata", scene.entrance)
                        labeled("Uscita", scene.exit)
                        labeled("Luci", scene.lightingNotes)
                        labeled("Microfoni", scene.micNotes)
                        labeled("Effetti", scene.effectsNotes)
                        if !scene.artists.isEmpty { labeled("In scena", scene.artists.joined(separator: ", ")) }
                        if !scene.narrators.isEmpty { labeled("Voce", scene.narrators.joined(separator: ", ")) }
                        Text("PROMEMORIA")
                            .font(.boothSection)
                            .foregroundStyle(Booth.muted)
                        Text("Non blocca il GO.").font(.caption).foregroundStyle(Booth.muted)
                        ForEach(scene.checklist) { item in
                            Button {
                                model.dispatch(.toggleCheck(item.id))
                            } label: {
                                HStack(alignment: .top) {
                                    Image(systemName: model.session.checkedItemIDs.contains(item.id) ? "checkmark.square" : "square")
                                    Text(item.text).font(.callout).multilineTextAlignment(.leading)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.text)
                            .accessibilityHint("Promemoria. Non blocca il GO.")
                        }
                        if !scene.props.isEmpty {
                            Text("OGGETTI").font(.boothSection).foregroundStyle(Booth.muted)
                            ForEach(scene.props) { prop in
                                Text("\(phaseName(prop.phase)): \(prop.name)\(prop.assignee.map { " — \($0)" } ?? "")")
                                    .font(.callout)
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            HStack {
                Button("Scena precedente") { model.dispatch(.retreatScene) }
                    .help("Opzione freccia sinistra. Non cambia audio né video.")
                Button("Scena successiva") { model.dispatch(.advanceScene) }
                    .help("Opzione freccia destra. Non cambia audio né video.")
            }
            .padding(10)
        }
        .background(Booth.panel)
        .accessibilityElement(children: .contain)
    }

    private func sceneBlock(_ label: String, _ scene: StageCueKit.Scene?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.boothSection).foregroundStyle(Booth.muted)
            if let scene {
                Text(scene.indicativeTime ?? "—").font(.boothCue).foregroundStyle(Booth.amber)
                Text(scene.title).font(.headline)
                Text(scene.sceneDescription).font(.callout).foregroundStyle(Booth.muted)
                if !scene.durationNote.isEmpty {
                    Text(scene.durationNote).font(.caption).foregroundStyle(Booth.muted)
                }
            } else {
                Text("Nessuna scena.").foregroundStyle(Booth.muted)
            }
        }
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(.boothSection).foregroundStyle(Booth.muted)
            Text(value.isEmpty ? "Non indicato nel copione." : value).font(.callout)
        }
    }

    private func phaseName(_ phase: PropPhase) -> String {
        switch phase {
        case .prepare: return "Preparare"
        case .place: return "In scena"
        case .strike: return "Via"
        }
    }
}
