import Foundation

/// Modello della scaletta di palco stampabile. La stampa è P1: qui c'è solo il dato.
public struct RunSheet: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var indicativeTime: String?
        public var title: String
        public var cueIDs: [String]
        public var startSignal: String
        public var endSignal: String
        public var propLines: [String]
        public var assignees: [String]
        public var needsConfirmation: Bool
    }

    public var title: String
    public var rows: [Row]

    public func plainText() -> String {
        var lines: [String] = [title, ""]
        for row in rows {
            let time = row.indicativeTime ?? "—"
            lines.append("\(time)  \(row.title)")
            if !row.cueIDs.isEmpty { lines.append("  Cue: \(row.cueIDs.joined(separator: ", "))") }
            if !row.startSignal.isEmpty { lines.append("  Attacco: \(row.startSignal)") }
            if !row.endSignal.isEmpty { lines.append("  Fine: \(row.endSignal)") }
            for prop in row.propLines { lines.append("  Oggetto: \(prop)") }
            if !row.assignees.isEmpty { lines.append("  Chi: \(row.assignees.joined(separator: ", "))") }
            if row.needsConfirmation { lines.append("  DA CONFERMARE") }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

public enum RunSheetBuilder {
    public static func make(show: ShowDocument) -> RunSheet {
        let rows = show.scenes.map { scene in
            let propLines = scene.props.map { prop in
                var line = "\(prop.phase.rawValue): \(prop.name)"
                if let quantity = prop.quantity { line += " ×\(quantity)" }
                if let place = prop.storageLocation, !place.isEmpty { line += " — \(place)" }
                if prop.needsConfirmation { line += " (da confermare)" }
                return line
            }
            var people = scene.props.compactMap(\.assignee)
            people.append(contentsOf: scene.checklist.compactMap(\.assignee))
            var seen = Set<String>()
            people = people.filter { seen.insert($0).inserted }
            return RunSheet.Row(
                id: scene.id,
                indicativeTime: scene.indicativeTime,
                title: scene.title,
                cueIDs: scene.cueIDs,
                startSignal: scene.startSignal,
                endSignal: scene.endSignal,
                propLines: propLines,
                assignees: people,
                needsConfirmation: scene.needsConfirmation
            )
        }
        return RunSheet(title: show.title, rows: rows)
    }
}

public struct PropInventoryLine: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var sceneTitle: String
    public var phase: PropPhase
    public var quantity: Int?
    public var storageLocation: String?
    public var assignee: String?
    public var needsConfirmation: Bool
}

public enum PropInventory {
    public static func lines(show: ShowDocument) -> [PropInventoryLine] {
        show.scenes.flatMap { scene in
            scene.props.map { prop in
                PropInventoryLine(
                    id: scene.id + ":" + prop.id,
                    name: prop.name,
                    sceneTitle: scene.title,
                    phase: prop.phase,
                    quantity: prop.quantity,
                    storageLocation: prop.storageLocation,
                    assignee: prop.assignee,
                    needsConfirmation: prop.needsConfirmation
                )
            }
        }
    }
}
