import StageCueKit
import SwiftUI

@main
enum StageCueMain {
    static func main() {
        if CommandLine.arguments.contains("--engine-self-test") {
            exit(Int32(EngineSelfTest.run()))
        }
        if let index = CommandLine.arguments.firstIndex(of: "--preflight"), CommandLine.arguments.count > index + 1 {
            exit(Int32(PreflightCLI.run(rootPath: CommandLine.arguments[index + 1])))
        }
        StageCueApp.main()
    }
}

struct StageCueApp: App {
    @State private var model = AppModel()

    var body: some SwiftUI.Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onAppear { model.start() }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .saveItem) {
                Button("Salva") { model.saveShow() }
                    .keyboardShortcut("s", modifiers: .command)
            }
        }
    }
}

enum PreflightCLI {
    static func run(rootPath: String) -> Int32 {
        guard let url = Bundle.main.url(forResource: "VociDelNatale", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let stored = try? ShowStore.load(data: data) else {
            fputs("Seed illeggibile.\n", stderr)
            return 1
        }
        let show = stored.document
        let root = URL(fileURLWithPath: rootPath, isDirectory: true)
        let findings = MediaInspector.findings(show: show, root: root)
        var issues = ShowValidator.validate(show)
        issues.append(contentsOf: MediaInspector.issues(show: show, findings: findings, excluded: []))
        let blocking = issues.filter { $0.severity == .blocking }
        print("cue \(show.cues.count) scene \(show.scenes.count) file \(findings.count)")
        for issue in issues {
            print("\(issue.severity == .blocking ? "BLOCCO" : "AVVISO") \(issue.message)")
        }
        let empty = show.scenes.filter { $0.cueIDs.isEmpty }.count
        print("scene senza cue \(empty)")
        return blocking.isEmpty ? 0 : 2
    }
}
