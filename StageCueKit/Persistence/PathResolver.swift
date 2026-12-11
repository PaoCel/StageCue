import Foundation

public enum MediaPathError: Error, Equatable, Sendable {
    case absolute
    case traversal
    case escapesRoot
    case symlinkOutside
    case missing

    public var operatorMessage: String {
        switch self {
        case .absolute: return "Il percorso del file non può essere assoluto."
        case .traversal: return "Il percorso non può risalire di cartella."
        case .escapesRoot: return "Il file esce dalla cartella media."
        case .symlinkOutside: return "Il collegamento punta fuori dalla cartella media."
        case .missing: return "File assente nella cartella media."
        }
    }
}

public enum PathResolver {
    public static func resolve(relative: String, root: URL) -> Result<URL, MediaPathError> {
        let trimmed = relative.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") || trimmed.contains("://") {
            return .failure(.absolute)
        }
        if trimmed.contains("..") { return .failure(.traversal) }
        let rootURL = root.standardizedFileURL
        var url = rootURL
        for part in trimmed.split(separator: "/", omittingEmptySubsequences: true) {
            url.append(component: String(part))
        }
        let standard = url.standardizedFileURL
        let rootPath = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        guard standard.path == rootURL.path || standard.path.hasPrefix(rootPath) else {
            return .failure(.escapesRoot)
        }
        if FileManager.default.fileExists(atPath: standard.path) == false {
            return .failure(.missing)
        }
        let values = try? standard.resourceValues(forKeys: [.isSymbolicLinkKey])
        if values?.isSymbolicLink == true {
            let destination = standard.resolvingSymlinksInPath()
            guard destination.path == rootURL.path || destination.path.hasPrefix(rootPath) else {
                return .failure(.symlinkOutside)
            }
        }
        return .success(standard)
    }
}
