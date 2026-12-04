import Foundation
import Zip

/// An IPA the user imported, kept under Documents/Apps/<id>/.
///
/// The original IPA is stored as-is; the icon is extracted once at import
/// so the list never has to unzip anything to draw.
struct ImportedApp: Identifiable, Codable, Equatable {
    let id: UUID
    var displayName: String
    var bundleID: String
    var version: String
    /// True when the IPA already carries a signature.
    var isSigned: Bool
    /// File name of the extracted icon inside this app's folder, if any.
    var iconFileName: String?
    var addedAt: Date
}

/// Owns the on-disk app library.
@MainActor
final class AppLibrary: ObservableObject {
    @Published private(set) var apps: [ImportedApp] = []

    static let shared = AppLibrary()

    private let fileManager = FileManager.default

    var libraryURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Apps", isDirectory: true)
    }

    private init() {
        load()
    }

    // MARK: - Persistence

    func load() {
        apps = []
        guard let dirs = try? fileManager.contentsOfDirectory(
            at: libraryURL, includingPropertiesForKeys: nil
        ) else { return }
        for dir in dirs {
            let metaURL = dir.appendingPathComponent("metadata.json")
            guard
                let data = try? Data(contentsOf: metaURL),
                let app = try? JSONDecoder().decode(ImportedApp.self, from: data)
            else { continue }
            apps.append(app)
        }
        apps.sort { $0.addedAt > $1.addedAt }
    }

    // MARK: - Import

    enum ImportError: LocalizedError {
        case unreadableIPA
        case unzipFailed
        case invalidApp(String)

        var errorDescription: String? {
            switch self {
            case .unreadableIPA:
                "读不到这个 IPA 文件，请重新选择。"
            case .unzipFailed:
                "这个 IPA 解不开，可能文件损坏了。"
            case .invalidApp(let detail):
                detail
            }
        }
    }

    /// Copy an IPA into the library and read its metadata.
    ///
    /// The heavy work (copy + unzip + metadata read) runs off the main
    /// actor so importing a big IPA never freezes the UI.
    /// - Returns: the imported app.
    func importIPA(from sourceURL: URL) async throws -> ImportedApp {
        let needsScope = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if needsScope { sourceURL.stopAccessingSecurityScopedResource() }
        }
        let id = UUID()
        let dir = libraryURL.appendingPathComponent(id.uuidString, isDirectory: true)
        let ipaURL = dir.appendingPathComponent("original.ipa")

        let imported = try await Task.detached(priority: .userInitiated) {
            let fileManager = FileManager.default
            do {
                try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
                if fileManager.fileExists(atPath: ipaURL.path) {
                    try fileManager.removeItem(at: ipaURL)
                }
                try fileManager.copyItem(at: sourceURL, to: ipaURL)
            } catch {
                try? fileManager.removeItem(at: dir)
                throw ImportError.unreadableIPA
            }

            let info: AppBundleInfo
            let iconFileName: String?
            let isSigned: Bool
            do {
                let workDir = fileManager.temporaryDirectory
                    .appendingPathComponent("HAoSignImport-\(id.uuidString)", isDirectory: true)
                try? fileManager.removeItem(at: workDir)
                defer { try? fileManager.removeItem(at: workDir) }
                try Zip.unzipFile(ipaURL, destination: workDir, overwrite: true, password: nil, progress: nil)
                guard
                    let payload = try? fileManager.contentsOfDirectory(
                        at: workDir.appendingPathComponent("Payload"),
                        includingPropertiesForKeys: nil
                    ),
                    let appDir = payload.first(where: { $0.pathExtension == "app" })
                else {
                    throw AppBundleInfo.BundleInfoError.noInfoPlist
                }
                info = try AppBundleInfo.read(from: appDir)
                if let icon = info.iconFileName {
                    let source = appDir.appendingPathComponent(icon)
                    let dest = dir.appendingPathComponent("icon.png")
                    try? fileManager.copyItem(at: source, to: dest)
                    iconFileName = fileManager.fileExists(atPath: dest.path) ? "icon.png" : nil
                } else {
                    iconFileName = nil
                }
                if let executable = info.executableName {
                    isSigned = ZsignBridge.isSigned(
                        executablePath: appDir
                            .appendingPathComponent(executable).path
                    )
                } else {
                    isSigned = false
                }
            } catch let error as AppBundleInfo.BundleInfoError {
                try? fileManager.removeItem(at: dir)
                throw ImportError.invalidApp(error.localizedDescription)
            } catch {
                try? fileManager.removeItem(at: dir)
                throw ImportError.unzipFailed
            }

            return ImportedApp(
                id: id,
                displayName: info.displayName,
                bundleID: info.bundleID,
                version: info.version,
                isSigned: isSigned,
                iconFileName: iconFileName,
                addedAt: Date()
            )
        }.value

        do {
            let meta = try JSONEncoder().encode(imported)
            try meta.write(to: dir.appendingPathComponent("metadata.json"), options: .atomic)
        } catch {
            try? fileManager.removeItem(at: dir)
            throw ImportError.unreadableIPA
        }
        apps.insert(imported, at: 0)
        return imported
    }

    // MARK: - Delete / lookup

    func delete(_ app: ImportedApp) {
        let dir = libraryURL.appendingPathComponent(app.id.uuidString)
        try? fileManager.removeItem(at: dir)
        apps.removeAll { $0.id == app.id }
    }

    func ipaURL(for app: ImportedApp) -> URL {
        libraryURL
            .appendingPathComponent(app.id.uuidString)
            .appendingPathComponent("original.ipa")
    }

    func iconURL(for app: ImportedApp) -> URL? {
        guard let name = app.iconFileName else { return nil }
        let url = libraryURL
            .appendingPathComponent(app.id.uuidString)
            .appendingPathComponent(name)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }
}
