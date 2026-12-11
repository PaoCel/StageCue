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
        if FileManager.default.fileExists(atPath: standard.path) {
            let kind = try? standard.resourceValues(forKeys: [.isRegularFileKey])
            if kind?.isRegularFile == true {
                return accept(standard, root: rootURL, rootPath: rootPath)
            }
        }
        guard let found = search(named: standard.lastPathComponent, under: rootURL) else {
            return .failure(.missing)
        }
        return accept(found, root: rootURL, rootPath: rootPath)
    }

    /// The cue names the file. If that exact path is missing, use the copy that exists
    /// under the show folder. The definitive regia folder wins over the superseded archive.
    private static func search(named name: String, under root: URL) -> URL? {
        guard !name.isEmpty, name != "/", name != "." else { return nil }
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return nil }
        var hits: [URL] = []
        for case let url as URL in enumerator {
            if url.lastPathComponent == "build" || url.lastPathComponent == "DerivedData" {
                enumerator.skipDescendants()
                continue
            }
            guard url.lastPathComponent == name else { continue }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            if values?.isRegularFile == true {
                hits.append(url)
            }
        }
        return hits.min { rank($0) < rank($1) }
    }

    private static func rank(_ url: URL) -> (Int, Int) {
        let path = url.path
        let archive = path.contains("ARCHIVIO") || path.contains("superati")
        let finale = path.contains("REGIA 11-12 FINALE")
        let draft = path.contains("anteprima") || path.contains("/Originali/") || path.contains("EXTRA")
        let rank: Int
        if finale && !archive {
            rank = 0
        } else if !archive && !draft {
            rank = 1
        } else if !archive {
            rank = 2
        } else {
            rank = 3
        }
        return (rank, path.count)
    }

    private static func accept(_ url: URL, root: URL, rootPath: String) -> Result<URL, MediaPathError> {
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
        if values?.isSymbolicLink == true {
            let destination = url.resolvingSymlinksInPath()
            guard destination.path == root.path || destination.path.hasPrefix(rootPath) else {
                return .failure(.symlinkOutside)
            }
        }
        return .success(url.standardizedFileURL)
    }
}
