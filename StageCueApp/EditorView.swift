import AppKit
import StageCueKit
import SwiftUI
import UniformTypeIdentifiers

/// Three steps: choose a passage, change its picture, music, or words, then save.
struct EditorView: View {
    @Environment(AppModel.self) private var model
    @State private var cueDraft = Cue(
        id: "",
        section: "",
        title: "",
        trigger: "",
        enabled: true,
        availability: .normal,
        visual: VisualAction(action: .black, endPolicy: .manual, gain: 0, transitionSeconds: 0)
    )
    @State private var sceneDraft = StageCueKit.Scene(id: "", title: "", sceneDescription: "")
    @State private var notice = ""
    @State private var formToken = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text("Modifica")
                    .font(.headline)
                if !notice.isEmpty {
                    Text(notice)
                        .font(.callout)
                        .foregroundStyle(Booth.muted)
                }
                Spacer()
                Button("Annulla") { revert() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.muted)
                BoothButton(title: "Salva nello spettacolo", prominent: true) { save() }
                Button(model.parachuteOpen ? "Torna al banco" : "Torna alla preparazione") { close() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.ink)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            HStack(alignment: .top, spacing: 0) {
                passageList
                    .frame(width: 280)
                ScrollView {
                    form
                        .id(formToken)
                        .padding(28)
                        .frame(maxWidth: 720, alignment: .leading)
                }
            }
        }
        .background(Booth.background)
        .onAppear {
            if cueDraft.id.isEmpty { select(model.document.cues.first?.id) }
        }
        .onDisappear { commit(reloadPreview: false) }
    }

    private var passageList: some View {
        ScrollViewReader { proxy in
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
                        Button {
                            select(cue.id)
                        } label: {
                            Text(cue.title)
                                .font(.body)
                                .foregroundStyle(cue.id == cueDraft.id ? Booth.amber : (cue.enabled ? Booth.ink : Booth.muted))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 8)
                                .background(cue.id == cueDraft.id ? Booth.raised : Color.clear)
                        }
                        .buttonStyle(.plain)
                        .id(cue.id)
                    }
                }
                .padding(.bottom, 18)
            }
            .onAppear {
                if !cueDraft.id.isEmpty { proxy.scrollTo(cueDraft.id, anchor: .center) }
            }
            .onChange(of: cueDraft.id) { _, id in
                guard !id.isEmpty else { return }
                proxy.scrollTo(id, anchor: .center)
            }
        }
        .background(Booth.panel)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 28) {
            if cueDraft.id.isEmpty {
                Text("Scegli un passaggio.")
                    .font(.title3)
                    .foregroundStyle(Booth.muted)
            } else {
                Text(cueDraft.title.isEmpty ? "Senza titolo" : cueDraft.title)
                    .font(.title2)
                if !cueDraft.enabled || cueDraft.availability == .placeholder {
                    Text(cueDraft.availability == .placeholder ? "Questo passaggio non ha un file." : "Spento: non parte con Vai.")
                        .font(.callout)
                        .foregroundStyle(Booth.muted)
                }
                pictureBlock
                musicBlock
                wordsBlock
                if !sceneDraft.id.isEmpty {
                    sceneBlock
                }
                lineup
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pictureBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Immagine o video")
                .font(.headline)
            preview
                .id(model.previewRevision)
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: 520)
                .background(Color.black)
                .overlay(Rectangle().stroke(Booth.line, lineWidth: 1))
            Text(pictureSentence)
                .font(.callout)
                .foregroundStyle(Booth.muted)
            HStack(spacing: 16) {
                BoothButton(title: "Cambia immagine o video") { pickPicture() }
                if cueDraft.visual.action == .image || cueDraft.visual.action == .video {
                    Button("Togli") { clearPicture() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Booth.muted)
                }
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        if cueDraft.visual.action == .keep {
            Color.black.overlay(Text("Resta l’immagine di prima").foregroundStyle(Booth.muted))
        } else if cueDraft.visual.action == .black || cueDraft.visual.file == nil {
            Color.black.overlay(Text("Nero").foregroundStyle(Booth.muted))
        } else if let image = model.thumbnails[cueDraft.id] {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .id(model.previewRevision)
        } else if model.previewMisses.contains(cueDraft.id) {
            Color.black.overlay(Text("Non riesco a mostrarla.").foregroundStyle(Booth.muted))
        } else {
            Color.black.overlay(Text("Un momento").foregroundStyle(Booth.muted))
        }
    }

    private var pictureSentence: String {
        switch cueDraft.visual.action {
        case .black: return "Schermo nero."
        case .keep: return "Resta l’immagine già in onda."
        case .image: return cueDraft.visual.file == nil ? "Manca l’immagine." : "Immagine pronta."
        case .video: return cueDraft.visual.file == nil ? "Manca il video." : "Video pronto."
        }
    }

    private var musicBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Musica")
                .font(.headline)
            Text(musicSentence)
                .font(.callout)
                .foregroundStyle(Booth.muted)
            HStack(spacing: 16) {
                BoothButton(title: hasMusic ? "Cambia musica" : "Aggiungi musica") { pickMusic() }
                if hasMusic {
                    Button("Togli musica") { clearMusic() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Booth.muted)
                }
            }
        }
    }

    private var hasMusic: Bool {
        cueDraft.audio.contains { $0.channel == .music && $0.action == .play && !($0.file ?? "").isEmpty }
    }

    private var musicSentence: String {
        var lines = [hasMusic ? "Musica pronta." : "Nessuna musica."]
        if cueDraft.visual.action == .video, cueDraft.visual.gain > 0 {
            lines.append("Il video ha anche il suo suono.")
        }
        return lines.joined(separator: " ")
    }

    private var wordsBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Parole")
                .font(.headline)
            field("Titolo", text: $cueDraft.title)
            field("Quando premere", text: $cueDraft.trigger, axis: .vertical)
            field("Quando finisce", text: $cueDraft.stopHint, axis: .vertical)
            field("Note", text: $cueDraft.notes, axis: .vertical)
        }
    }

    private var sceneBlock: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                field("Nome della scena", text: $sceneDraft.title)
                field("Descrizione", text: $sceneDraft.sceneDescription, axis: .vertical)
                field("Nota da confermare", text: $sceneDraft.confirmationNote, axis: .vertical)
                if !sceneDraft.checklist.isEmpty {
                    Text("Promemoria")
                        .font(.caption)
                        .foregroundStyle(Booth.muted)
                    ForEach(sceneDraft.checklist) { item in
                        TextField("Promemoria", text: checklistText(item.id), axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                field("Quando", text: $sceneDraft.startSignal, axis: .vertical)
                field("Fine", text: $sceneDraft.endSignal, axis: .vertical)
                field("Entrata", text: $sceneDraft.entrance, axis: .vertical)
                field("Uscita", text: $sceneDraft.exit, axis: .vertical)
                field("Luci", text: $sceneDraft.lightingNotes, axis: .vertical)
                field("Microfoni", text: $sceneDraft.micNotes, axis: .vertical)
                field("Effetti", text: $sceneDraft.effectsNotes, axis: .vertical)
            }
            .padding(.top, 8)
        } label: {
            Text("Note della scena \(sceneDraft.title)")
                .font(.headline)
        }
    }

    private var lineup: some View {
        HStack {
            if cueDraft.enabled, cueDraft.availability != .placeholder {
                Button("Togli dalla scaletta") { cueDraft.enabled = false }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.muted)
            } else {
                Button("Metti in scaletta") { enableCue() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.ink)
            }
            Spacer()
            Button("Nuova slide dopo questa") { addSlide() }
                .buttonStyle(.plain)
                .foregroundStyle(Booth.ink)
            Button("Togli questa slide") { removeSlide() }
                .buttonStyle(.plain)
                .foregroundStyle(Booth.muted)
        }
    }

    private func field(_ title: String, text: Binding<String>, axis: Axis = .horizontal) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Booth.muted)
            TextField(title, text: text, axis: axis)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func checklistText(_ id: String) -> Binding<String> {
        Binding(
            get: { sceneDraft.checklist.first { $0.id == id }?.text ?? "" },
            set: { value in
                guard let index = sceneDraft.checklist.firstIndex(where: { $0.id == id }) else { return }
                sceneDraft.checklist[index].text = value
            }
        )
    }

    private func select(_ id: String?) {
        guard let id, id != cueDraft.id else { return }
        commit(reloadPreview: false)
        notice = ""
        guard let cue = model.document.cue(id) else { return }
        cueDraft = cue
        sceneDraft = model.document.scenes.first { $0.cueIDs.contains(id) }
            ?? StageCueKit.Scene(id: "", title: "", sceneDescription: "")
        formToken += 1
        model.thumbnails.removeValue(forKey: id)
        model.loadPreview(for: id)
    }

    private func save() {
        let before = model.status
        let wrote = commit(reloadPreview: false)
        if wrote {
            notice = "Salvato nello spettacolo."
        } else if model.status != before {
            notice = "Salvataggio non riuscito."
        } else {
            notice = "Niente da salvare."
        }
    }

    @discardableResult
    private func commit(reloadPreview: Bool) -> Bool {
        guard !cueDraft.id.isEmpty else { return false }
        let cueChanged = model.document.cue(cueDraft.id) != cueDraft
        let sceneChanged = !sceneDraft.id.isEmpty && model.document.scene(sceneDraft.id) != sceneDraft
        guard cueChanged || sceneChanged else { return false }
        let cue = cueDraft
        let scene = sceneDraft
        let previousFile = model.document.cue(cue.id)?.visual.file
        model.edit { show in
            if let index = show.cues.firstIndex(where: { $0.id == cue.id }) {
                show.cues[index] = cue
            }
            if !scene.id.isEmpty, let index = show.scenes.firstIndex(where: { $0.id == scene.id }) {
                show.scenes[index] = scene
            }
        }
        if reloadPreview || previousFile != cue.visual.file {
            model.thumbnails.removeValue(forKey: cue.id)
            model.loadPreview(for: cue.id)
            model.refreshMediaList()
        }
        return model.status == "Salvato nello spettacolo."
    }

    private func close() {
        commit(reloadPreview: false)
        if model.parachuteOpen {
            model.parachuteOpen = false
        } else {
            model.dispatch(.setPhase(.preflight))
        }
    }

    private func addSlide() {
        guard let id = model.insertPassage(after: cueDraft.id) else { return }
        select(id)
        notice = "Slide aggiunta. Quello che è in onda non si è fermato."
    }

    private func removeSlide() {
        let id = cueDraft.id
        guard model.removePassage(id) else {
            notice = model.status
            return
        }
        select(model.document.cues.first?.id)
        notice = "Slide tolta. Quello che è in onda non si è fermato."
    }

    private func revert() {
        let dirty = model.document.cue(cueDraft.id) != cueDraft
            || (!sceneDraft.id.isEmpty && model.document.scene(sceneDraft.id) != sceneDraft)
        if dirty {
            reload()
            notice = "Modifiche non salvate annullate."
            return
        }
        model.undo()
        reload()
        notice = "Annullato."
    }

    private func reload() {
        let id = cueDraft.id
        if let cue = model.document.cue(id) { cueDraft = cue }
        if let scene = model.document.scenes.first(where: { $0.cueIDs.contains(id) }) {
            sceneDraft = scene
        }
        formToken += 1
        model.thumbnails.removeValue(forKey: id)
        model.loadPreview(for: id)
    }

    private func pickPicture() {
        pick(message: "Scegli l’immagine o il video di questo passaggio.", types: [.image, .movie, .mpeg4Movie, .quickTimeMovie]) { url in
            switch mediaKind(url) {
            case .image:
                attachPicture(url, image: true)
            case .video:
                attachPicture(url, image: false)
            default:
                notice = "Scegli un’immagine o un video."
            }
        }
    }

    private func pickMusic() {
        pick(message: "Scegli la musica di questo passaggio.", types: [.audio, .mp3, .mpeg4Audio, .wav]) { url in
            guard mediaKind(url) == .music else {
                notice = "Scegli una musica."
                return
            }
            guard let stored = model.adoptMedia(from: url) else {
                notice = "Non riesco a mettere la musica nello spettacolo."
                return
            }
            if let index = cueDraft.audio.firstIndex(where: { $0.channel == .music && $0.action == .play }) {
                cueDraft.audio[index].file = stored
                if cueDraft.audio[index].gain == nil { cueDraft.audio[index].gain = 1 }
            } else {
                cueDraft.audio.append(AudioAction(channel: .music, action: .play, file: stored, gain: 1, loop: false, fadeSeconds: 0))
            }
            wakeIfNeeded()
            notice = "Musica pronta. Salva nello spettacolo."
        }
    }

    private func attachPicture(_ url: URL, image: Bool) {
        guard let stored = model.adoptMedia(from: url) else {
            notice = "Non riesco a mettere il file nello spettacolo."
            return
        }
        let wasLoop = cueDraft.visual.endPolicy == .loop
        let wasVisual = cueDraft.visual.action == .image || cueDraft.visual.action == .video
        cueDraft.visual.file = stored
        if image {
            cueDraft.visual.action = .image
            cueDraft.visual.endPolicy = .manual
            cueDraft.visual.gain = 0
        } else {
            cueDraft.visual.action = .video
            if !wasVisual && !wasLoop { cueDraft.visual.endPolicy = .black }
            if cueDraft.visual.gain == 0 { cueDraft.visual.gain = 1 }
        }
        wakeIfNeeded()
        model.thumbnails.removeValue(forKey: cueDraft.id)
        let wrote = commit(reloadPreview: true)
        notice = wrote ? "Immagine pronta, salvata nello spettacolo." : "Salvataggio non riuscito."
    }

    private func clearPicture() {
        cueDraft.visual.action = .black
        cueDraft.visual.file = nil
        cueDraft.visual.gain = 0
        cueDraft.visual.endPolicy = .manual
        model.thumbnails.removeValue(forKey: cueDraft.id)
        notice = "Immagine tolta. Salva nello spettacolo."
    }

    private func clearMusic() {
        cueDraft.audio.removeAll { $0.channel == .music && $0.action == .play }
        notice = "Musica tolta. Salva nello spettacolo."
    }

    private func wakeIfNeeded() {
        if cueDraft.availability == .placeholder {
            cueDraft.availability = .normal
            cueDraft.enabled = true
        }
    }

    private func enableCue() {
        let alert = NSAlert()
        alert.messageText = "Mettere in scaletta «\(cueDraft.title)»?"
        alert.informativeText = "Vai potrà mandarlo in onda."
        alert.addButton(withTitle: "Metti in scaletta")
        alert.addButton(withTitle: "Annulla")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if cueDraft.availability == .placeholder, cueDraft.visual.file == nil, !hasMusic {
            notice = "Prima scegli un’immagine, un video o una musica."
            return
        }
        cueDraft.enabled = true
        if cueDraft.availability == .placeholder { cueDraft.availability = .normal }
        notice = "In scaletta. Salva nello spettacolo."
    }

    private func pick(message: String, types: [UTType], accept: (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = types
        panel.message = message
        panel.prompt = "Usa questo"
        if let root = model.mediaRoot { panel.directoryURL = root }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        accept(url)
    }

    private func mediaKind(_ url: URL) -> MediaKind? {
        switch url.pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "heic", "tif", "tiff", "gif", "webp": return .image
        case "mp4", "mov", "m4v": return .video
        case "mp3", "wav", "m4a", "aiff", "aif", "aac": return .music
        default: return nil
        }
    }

    private enum MediaKind { case image, video, music }
}
