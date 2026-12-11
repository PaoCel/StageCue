import AppKit
import StageCueKit
import SwiftUI

struct EditorView: View {
    @Environment(AppModel.self) private var model
    @State private var sceneID: String?
    @State private var cueID: String?
    @State private var draft = StageCueKit.Scene(id: "", title: "", sceneDescription: "")
    @State private var cueDraft = Cue(
        id: "",
        section: "",
        title: "",
        trigger: "",
        enabled: true,
        availability: .normal,
        visual: VisualAction(action: .black, endPolicy: .manual, gain: 0, transitionSeconds: 0)
    )
    @State private var showScenes = true

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.document.title).font(.headline)
                Spacer()
                Button("Preparazione") {
                    commitScene()
                    commitCue()
                    model.dispatch(.setPhase(.preflight))
                }
                .buttonStyle(.plain)
                Button("Annulla") { model.undo() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Booth.muted)
                Button("Salva") {
                    commitScene()
                    commitCue()
                    model.saveShow()
                }
                .buttonStyle(.plain)
                .foregroundStyle(Booth.muted)
                Button("Esci") {
                    commitScene()
                    commitCue()
                    model.desk = .home
                }
                .buttonStyle(.plain)
                .foregroundStyle(Booth.muted)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            HStack(spacing: 0) {
                List(selection: showScenes ? Binding(get: { sceneID }, set: { selectScene($0) }) : Binding(get: { cueID }, set: { selectCue($0) })) {
                    if showScenes {
                        ForEach(model.document.scenes) { scene in
                            Text(scene.title).tag(Optional(scene.id))
                        }
                    } else {
                        ForEach(model.document.cues) { cue in
                            Text(cue.title).tag(Optional(cue.id))
                        }
                    }
                }
                .frame(width: 280)
                ScrollView {
                    if showScenes { sceneForm } else { cueForm }
                }
                .padding(16)
            }
            HStack {
                Button(showScenes ? "Passaggi" : "Scene") { showScenes.toggle() }
                if showScenes {
                    Button("Nuova scena") { addScene() }
                    Button("Su") { moveScene(-1) }
                    Button("Giù") { moveScene(1) }
                    Button("Elimina scena") { deleteScene() }
                } else {
                    Button("Nero") { addCue(kind: .black) }
                    Button("Suono") { addCue(kind: .audio) }
                    Button("Importa filmato…") { model.importFiles() }
                    Button("Su") { moveCue(-1) }
                    Button("Giù") { moveCue(1) }
                    Button("Duplica") { duplicateCue() }
                    Button("Elimina") { deleteCue() }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .onAppear {
            if sceneID == nil { selectScene(model.document.scenes.first?.id) }
            if cueID == nil { selectCue(model.document.cues.first?.id) }
        }
    }

    private var sceneForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Scena").font(.boothSection).foregroundStyle(Booth.amber)
            field("Titolo", text: $draft.title)
            field("Descrizione", text: $draft.sceneDescription, axis: .vertical)
            field("Orario indicativo", text: Binding(get: { draft.indicativeTime ?? "" }, set: { draft.indicativeTime = $0.isEmpty ? nil : $0 }))
            field("Nota durata", text: $draft.durationNote)
            field("In scena", text: Binding(get: { draft.artists.joined(separator: ", ") }, set: { draft.artists = split($0) }))
            field("Voci narranti", text: Binding(get: { draft.narrators.joined(separator: ", ") }, set: { draft.narrators = split($0) }))
            field("Entrata", text: $draft.entrance, axis: .vertical)
            field("Uscita", text: $draft.exit, axis: .vertical)
            field("Luci", text: $draft.lightingNotes, axis: .vertical)
            field("Microfoni", text: $draft.micNotes, axis: .vertical)
            field("Effetti", text: $draft.effectsNotes, axis: .vertical)
            field("Segnale di attacco", text: $draft.startSignal, axis: .vertical)
            field("Segnale di fine", text: $draft.endSignal, axis: .vertical)
            Toggle("Da confermare", isOn: $draft.needsConfirmation)
            field("Nota di conferma", text: $draft.confirmationNote, axis: .vertical)
            Text("Promemoria").font(.boothSection).foregroundStyle(Booth.muted)
            ForEach(draft.checklist) { item in
                HStack {
                    TextField("Voce", text: checklistText(item.id))
                    Button("Togli") { draft.checklist.removeAll { $0.id == item.id } }
                }
            }
            Button("Aggiungi promemoria") {
                draft.checklist.append(ChecklistItem(id: "k-\(UUID().uuidString.prefix(6))", text: ""))
            }
            Text("Oggetti").font(.boothSection).foregroundStyle(Booth.muted)
            ForEach(draft.props) { prop in
                HStack {
                    TextField("Nome", text: propName(prop.id))
                    Picker("Fase", selection: propPhase(prop.id)) {
                        Text("Preparare").tag(PropPhase.prepare)
                        Text("In scena").tag(PropPhase.place)
                        Text("Via").tag(PropPhase.strike)
                    }
                    .frame(width: 140)
                    Button("Togli") { draft.props.removeAll { $0.id == prop.id } }
                }
            }
            Button("Aggiungi oggetto") {
                draft.props.append(PropItem(id: "p-\(UUID().uuidString.prefix(6))", name: "", phase: .prepare))
            }
            Text("Passaggi di questa scena").font(.boothSection).foregroundStyle(Booth.muted)
            ForEach(model.document.cues) { cue in
                Toggle(cue.title, isOn: cueMembership(cue.id))
            }
        }
    }

    private var cueForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(cueDraft.title.isEmpty ? "Passaggio" : cueDraft.title).font(.title3)
            field("Sezione", text: $cueDraft.section)
            field("Titolo", text: $cueDraft.title)
            field("Battuta", text: $cueDraft.trigger, axis: .vertical)
            field("Dopo", text: $cueDraft.stopHint, axis: .vertical)
            field("Note", text: $cueDraft.notes, axis: .vertical)
            Toggle("Attivo nella sequenza", isOn: $cueDraft.enabled)
            Picker("Disponibilità", selection: $cueDraft.availability) {
                Text("In scaletta").tag(CueAvailability.normal)
                Text("Proposta").tag(CueAvailability.proposal)
                Text("Facoltativo").tag(CueAvailability.optional)
                Text("Riserva").tag(CueAvailability.reserve)
                Text("Non usare").tag(CueAvailability.placeholder)
            }
            Picker("Immagine", selection: $cueDraft.visual.action) {
                Text("Tieni").tag(VisualKind.keep)
                Text("Nero").tag(VisualKind.black)
                Text("Immagine").tag(VisualKind.image)
                Text("Video").tag(VisualKind.video)
            }
            Picker("A fine media", selection: $cueDraft.visual.endPolicy) {
                Text("Manuale").tag(EndPolicy.manual)
                Text("Nero").tag(EndPolicy.black)
                Text("Ultimo frame").tag(EndPolicy.hold)
                Text("Loop").tag(EndPolicy.loop)
                Text("Segui").tag(EndPolicy.follow)
            }
            HStack {
                Text(cueDraft.visual.file == nil ? "Nessun filmato" : "Filmato collegato")
                    .foregroundStyle(Booth.muted)
                Spacer()
                if cueDraft.visual.file != nil {
                    Button("Stacca") { cueDraft.visual.file = nil }
                        .buttonStyle(.plain)
                        .foregroundStyle(Booth.muted)
                }
            }
            HStack {
                Text("Volume del filmato")
                Slider(value: $cueDraft.visual.gain, in: 0...1)
            }
            Text("Audio").font(.boothSection).foregroundStyle(Booth.muted)
            ForEach(Array(cueDraft.audio.enumerated()), id: \.offset) { index, _ in
                Picker("Canale", selection: audioChannel(index)) {
                    Text("Musica").tag(AudioChannel.music)
                    Text("Effetto").tag(AudioChannel.effect)
                }
                Picker("Azione", selection: audioKind(index)) {
                    Text("Parti").tag(AudioKind.play)
                    Text("Stop").tag(AudioKind.stop)
                    Text("Sfuma").tag(AudioKind.fadeOut)
                    Text("Tieni").tag(AudioKind.keep)
                }
            }
            Button("Aggiungi azione audio") {
                cueDraft.audio.append(AudioAction(channel: .music, action: .keep, fadeSeconds: 0))
            }
        }
    }

    private func field(_ title: String, text: Binding<String>, axis: Axis = .horizontal) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Booth.muted)
            TextField(title, text: text, axis: axis)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func split(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private func selectScene(_ id: String?) {
        commitScene()
        sceneID = id
        if let id, let scene = model.document.scene(id) { draft = scene }
    }

    private func selectCue(_ id: String?) {
        commitCue()
        cueID = id
        if let id, let cue = model.document.cue(id) { cueDraft = cue }
    }

    private func commitScene() {
        guard !draft.id.isEmpty else { return }
        model.edit { show in
            guard let index = show.scenes.firstIndex(where: { $0.id == draft.id }) else { return }
            show.scenes[index] = draft
        }
    }

    private func commitCue() {
        guard !cueDraft.id.isEmpty else { return }
        model.edit { show in
            guard let index = show.cues.firstIndex(where: { $0.id == cueDraft.id }) else { return }
            show.cues[index] = cueDraft
        }
    }

    private func addScene() {
        let id = "S\(String(format: "%03d", model.document.scenes.count + 1))"
        let scene = StageCueKit.Scene(id: id, title: "Nuova scena", sceneDescription: "")
        model.edit { $0.scenes.append(scene) }
        draft = scene
        sceneID = id
        showScenes = true
    }

    private func addCue(kind: NewCue) {
        let id = String(format: "C%03d", model.document.cues.count + 1)
        var cue = Cue(
            id: id,
            section: "Nuovi",
            title: kind == .black ? "Nero" : "Audio su nero",
            trigger: "Manuale.",
            enabled: true,
            availability: .normal,
            visual: VisualAction(action: .black, endPolicy: .manual, gain: 0, transitionSeconds: 0)
        )
        if kind == .audio {
            cue.audio = [AudioAction(channel: .music, action: .play, file: "", gain: 1, loop: false, fadeSeconds: 0)]
        }
        model.edit { $0.cues.append(cue) }
        cueDraft = cue
        cueID = id
        showScenes = false
    }

    private func moveScene(_ delta: Int) {
        guard let id = sceneID, let index = model.document.scenes.firstIndex(where: { $0.id == id }) else { return }
        let target = index + delta
        guard model.document.scenes.indices.contains(target) else { return }
        commitScene()
        model.edit { show in
            let item = show.scenes.remove(at: index)
            show.scenes.insert(item, at: target)
        }
    }

    private func moveCue(_ delta: Int) {
        guard let id = cueID, let index = model.document.cues.firstIndex(where: { $0.id == id }) else { return }
        let target = index + delta
        guard model.document.cues.indices.contains(target) else { return }
        commitCue()
        model.edit { show in
            let item = show.cues.remove(at: index)
            show.cues.insert(item, at: target)
        }
    }

    private func deleteScene() {
        guard let id = sceneID else { return }
        confirm("Eliminare questa scena?") {
            model.edit { $0.scenes.removeAll { $0.id == id } }
            selectScene(model.document.scenes.first?.id)
        }
    }

    private func deleteCue() {
        guard let id = cueID else { return }
        confirm("Eliminare questo passaggio?") {
            model.edit { show in
                show.cues.removeAll { $0.id == id }
                for index in show.scenes.indices {
                    show.scenes[index].cueIDs.removeAll { $0 == id }
                }
            }
            selectCue(model.document.cues.first?.id)
        }
    }

    private func duplicateCue() {
        guard !cueDraft.id.isEmpty else { return }
        commitCue()
        var copy = cueDraft
        copy.id = String(format: "C%03d", model.document.cues.count + 1)
        copy.title += " copia"
        model.edit { $0.cues.append(copy) }
        cueDraft = copy
        cueID = copy.id
    }

    private func confirm(_ text: String, action: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = text
        alert.addButton(withTitle: "Elimina")
        alert.addButton(withTitle: "Annulla")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        action()
    }

    private func checklistText(_ id: String) -> Binding<String> {
        Binding(get: { draft.checklist.first { $0.id == id }?.text ?? "" }, set: { value in
            guard let index = draft.checklist.firstIndex(where: { $0.id == id }) else { return }
            draft.checklist[index].text = value
        })
    }

    private func propName(_ id: String) -> Binding<String> {
        Binding(get: { draft.props.first { $0.id == id }?.name ?? "" }, set: { value in
            guard let index = draft.props.firstIndex(where: { $0.id == id }) else { return }
            draft.props[index].name = value
        })
    }

    private func propPhase(_ id: String) -> Binding<PropPhase> {
        Binding(get: { draft.props.first { $0.id == id }?.phase ?? .prepare }, set: { value in
            guard let index = draft.props.firstIndex(where: { $0.id == id }) else { return }
            draft.props[index].phase = value
        })
    }

    private func cueMembership(_ id: String) -> Binding<Bool> {
        Binding(get: { draft.cueIDs.contains(id) }, set: { value in
            if value {
                if !draft.cueIDs.contains(id) { draft.cueIDs.append(id) }
            } else {
                draft.cueIDs.removeAll { $0 == id }
            }
        })
    }

    private func audioChannel(_ index: Int) -> Binding<AudioChannel> {
        Binding(get: { cueDraft.audio[index].channel }, set: { cueDraft.audio[index].channel = $0 })
    }

    private func audioKind(_ index: Int) -> Binding<AudioKind> {
        Binding(get: { cueDraft.audio[index].action }, set: { cueDraft.audio[index].action = $0 })
    }

    private enum NewCue { case black, audio }
}
